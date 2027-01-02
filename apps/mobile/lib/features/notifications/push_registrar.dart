import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'package:sebatpm/features/notifications/local_notifier.dart';

/// A push notification that arrived while the app was in the foreground.
class ForegroundPush {
  const ForegroundPush({
    required this.title,
    this.channelId,
    this.projectId,
    this.taskId,
  });

  final String title;

  /// Set for chat mentions (T-023).
  final String? channelId;

  /// Set for task comment mentions (T-013).
  final String? projectId;
  final String? taskId;
}

/// Whether this device gets pushes, as Settings shows it (T-031).
enum DevicePush {
  /// The phone app asks for permission by itself at sign-in.
  automatic,

  /// This browser cannot get pushes. On an iPhone, the web app must be added
  /// to the Home Screen first.
  unsupported,

  /// The browser can, but the member has not been asked yet. iPhones only
  /// allow asking from a tap, so the web app waits for one.
  needsPermission,

  /// The member said no; only the browser's settings can undo it.
  blocked,

  /// Pushes arrive on this device.
  on,
}

/// Maps the browser's answer to what Settings shows.
DevicePush devicePushFor({
  required bool supported,
  required AuthorizationStatus status,
}) {
  if (!supported) return DevicePush.unsupported;
  return switch (status) {
    AuthorizationStatus.authorized ||
    AuthorizationStatus.provisional => DevicePush.on,
    AuthorizationStatus.denied => DevicePush.blocked,
    AuthorizationStatus.notDetermined => DevicePush.needsPermission,
  };
}

/// What a web push link opens, as push data (T-031): the web app is opened
/// at `/?channel=…` or `/?project=…&task=…`.
Map<String, String> pushDataFromLink(Uri link) {
  final q = link.queryParameters;
  final project = q['project'];
  final task = q['task'];
  if (project != null &&
      project.isNotEmpty &&
      task != null &&
      task.isNotEmpty) {
    return {'projectId': project, 'taskId': task};
  }
  final channel = q['channel'];
  if (channel != null && channel.isNotEmpty) return {'channelId': channel};
  return const {};
}

/// Device push registration (T-023). Keeps `users/{uid}/private/push`
/// `fcmTokens` (private since T-006) in step
/// with the signed-in account and routes notification taps to a channel.
abstract class PushRegistrar {
  /// Requests permission, saves this device's token for [uid], and starts
  /// listening for taps and foreground messages.
  Future<void> register(String uid);

  /// Removes this device's token before sign-out, so the next account on the
  /// device does not receive the previous account's pushes.
  Future<void> unregister();

  /// Whether this device gets pushes (T-031).
  Future<DevicePush> status() async => DevicePush.automatic;

  /// Asks for permission from a tap and, if given, saves this device's
  /// token. Returns the status after asking.
  Future<DevicePush> enable() => status();
}

class FirebasePushRegistrar implements PushRegistrar {
  FirebasePushRegistrar({
    required this._messaging,
    required this._db,
    required this.onOpenChannel,
    required this.onForeground,
    this.onOpenTask,
    this.localNotifier,
    this.isChannelOnScreen,
    bool? web,
    this._launchLink,
  }) : _web = web ?? kIsWeb;

  final FirebaseMessaging _messaging;
  final FirebaseFirestore _db;

  /// Called with a channel id when the user taps a notification.
  final void Function(String channelId) onOpenChannel;

  /// Called with a task when the user taps a task-comment mention (T-013).
  final void Function(String projectId, String taskId)? onOpenTask;

  /// Called for pushes received while the app is open when [localNotifier]
  /// is missing or fails (Android shows none itself).
  final void Function(ForegroundPush push) onForeground;

  /// Shows foreground pushes as system notifications.
  final LocalNotifier? localNotifier;

  /// True when the user is already looking at the channel a push is about;
  /// such pushes are not shown (T-028).
  final bool Function(String channelId)? isChannelOnScreen;
  var _localReady = false;

  /// The web app (T-031): it never asks for permission without a tap, and a
  /// notification opens it at a link instead of reporting a tap.
  final bool _web;
  final Uri? _launchLink;

  /// The link the app was opened at is followed once, at the first sign-in.
  var _linkFollowed = false;

  String? _uid;
  String? _token;
  final _subs = <StreamSubscription<Object?>>[];

  @override
  Future<void> register(String uid) async {
    if (_uid == uid) return;
    await _stopListening();
    _uid = uid;

    if (_web) {
      await _registerWeb(uid);
      return;
    }
    await _messaging.requestPermission();
    final local = localNotifier;
    if (local != null && !_localReady) {
      try {
        await local.init(_route);
        _localReady = true;
      } catch (error) {
        debugPrint('Local notifications unavailable: $error');
      }
    }
    final token = await _messaging.getToken();
    if (token != null) await _saveToken(uid, token);

    _subs
      ..add(_messaging.onTokenRefresh.listen((t) => _saveToken(uid, t)))
      ..add(FirebaseMessaging.onMessageOpenedApp.listen(_handleOpened))
      ..add(FirebaseMessaging.onMessage.listen(_handleForeground));

    // App launched by tapping a notification while it was closed.
    final initial = await _messaging.getInitialMessage();
    if (initial != null) _handleOpened(initial);
  }

  /// Web: save a token only if permission was given before; Settings asks.
  Future<void> _registerWeb(String uid) async {
    if (!_linkFollowed) {
      _linkFollowed = true;
      final link = _launchLink ?? (kIsWeb ? Uri.base : null);
      final data = link == null
          ? const <String, String>{}
          : pushDataFromLink(link);
      if (data.isNotEmpty) _route(data);
    }
    if (await status() != DevicePush.on) return;
    await _startWebPush(uid);
  }

  Future<void> _startWebPush(String uid) async {
    final token = await _messaging.getToken();
    if (token != null) await _saveToken(uid, token);
    _subs
      ..add(_messaging.onTokenRefresh.listen((t) => _saveToken(uid, t)))
      ..add(FirebaseMessaging.onMessage.listen(_handleForeground));
  }

  @override
  Future<DevicePush> status() async {
    if (!_web) return DevicePush.automatic;
    final supported = await _messaging.isSupported();
    if (!supported) return DevicePush.unsupported;
    final settings = await _messaging.getNotificationSettings();
    return devicePushFor(supported: true, status: settings.authorizationStatus);
  }

  @override
  Future<DevicePush> enable() async {
    if (!_web) return DevicePush.automatic;
    if (!await _messaging.isSupported()) return DevicePush.unsupported;
    final settings = await _messaging.requestPermission();
    final result = devicePushFor(
      supported: true,
      status: settings.authorizationStatus,
    );
    final uid = _uid;
    if (result == DevicePush.on && uid != null && _token == null) {
      await _startWebPush(uid);
    }
    return result;
  }

  @override
  Future<void> unregister() async {
    final uid = _uid;
    final token = _token;
    await _stopListening();
    _uid = null;
    _token = null;
    try {
      if (uid != null && token != null) {
        await _db.doc('users/$uid/private/push').set({
          'fcmTokens': FieldValue.arrayRemove([token]),
        }, SetOptions(merge: true));
      }
      // Invalidate the token too: if the write above fails, the function
      // prunes the now-dead token instead of pushing to the wrong account.
      await _messaging.deleteToken();
    } catch (error) {
      debugPrint('Push unregister failed: $error');
    }
  }

  Future<void> _saveToken(String uid, String token) async {
    _token = token;
    await _db.doc('users/$uid/private/push').set({
      'fcmTokens': FieldValue.arrayUnion([token]),
    }, SetOptions(merge: true));
  }

  void _handleOpened(RemoteMessage message) => _route({
    for (final e in message.data.entries)
      if (e.value is String) e.key: e.value as String,
  });

  /// Opens what a notification points at: a task, else a channel.
  void _route(Map<String, String> data) {
    final projectId = _str(data['projectId']);
    final taskId = _str(data['taskId']);
    if (projectId != null && taskId != null) {
      onOpenTask?.call(projectId, taskId);
      return;
    }
    final channelId = _str(data['channelId']);
    if (channelId != null) onOpenChannel(channelId);
  }

  Future<void> _handleForeground(RemoteMessage message) async {
    final title = message.notification?.title;
    if (title == null) return;
    final data = message.data;
    final pushChannel = _str(data['channelId']);
    if (pushChannel != null &&
        (isChannelOnScreen?.call(pushChannel) ?? false)) {
      return;
    }
    final local = localNotifier;
    if (local != null && _localReady) {
      try {
        await local.show(
          title: title,
          body: message.notification?.body ?? '',
          data: {
            for (final e in data.entries)
              if (e.value is String) e.key: e.value as String,
          },
        );
        return;
      } catch (error) {
        debugPrint('Local notification failed: $error');
      }
    }
    onForeground(
      ForegroundPush(
        title: title,
        channelId: _str(data['channelId']),
        projectId: _str(data['projectId']),
        taskId: _str(data['taskId']),
      ),
    );
  }

  static String? _str(Object? v) => v is String && v.isNotEmpty ? v : null;

  Future<void> _stopListening() async {
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
  }
}
