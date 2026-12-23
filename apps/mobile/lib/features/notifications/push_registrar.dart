import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// A push notification that arrived while the app was in the foreground.
class ForegroundPush {
  const ForegroundPush({required this.title, this.channelId});

  final String title;
  final String? channelId;
}

/// Device push registration (T-023). Keeps `users/{uid}.fcmTokens` in step
/// with the signed-in account and routes notification taps to a channel.
abstract class PushRegistrar {
  /// Requests permission, saves this device's token for [uid], and starts
  /// listening for taps and foreground messages.
  Future<void> register(String uid);

  /// Removes this device's token before sign-out, so the next account on the
  /// device does not receive the previous account's pushes.
  Future<void> unregister();
}

class FirebasePushRegistrar implements PushRegistrar {
  FirebasePushRegistrar({
    required this._messaging,
    required this._db,
    required this.onOpenChannel,
    required this.onForeground,
  });

  final FirebaseMessaging _messaging;
  final FirebaseFirestore _db;

  /// Called with a channel id when the user taps a notification.
  final void Function(String channelId) onOpenChannel;

  /// Called for pushes received while the app is open (Android shows none).
  final void Function(ForegroundPush push) onForeground;

  String? _uid;
  String? _token;
  final _subs = <StreamSubscription<Object?>>[];

  @override
  Future<void> register(String uid) async {
    if (_uid == uid) return;
    await _stopListening();
    _uid = uid;

    await _messaging.requestPermission();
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

  @override
  Future<void> unregister() async {
    final uid = _uid;
    final token = _token;
    await _stopListening();
    _uid = null;
    _token = null;
    try {
      if (uid != null && token != null) {
        await _db.doc('users/$uid').update({
          'fcmTokens': FieldValue.arrayRemove([token]),
        });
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
    await _db.doc('users/$uid').set({
      'fcmTokens': FieldValue.arrayUnion([token]),
    }, SetOptions(merge: true));
  }

  void _handleOpened(RemoteMessage message) {
    final channelId = message.data['channelId'];
    if (channelId is String && channelId.isNotEmpty) onOpenChannel(channelId);
  }

  void _handleForeground(RemoteMessage message) {
    final title = message.notification?.title;
    if (title == null) return;
    final channelId = message.data['channelId'];
    onForeground(
      ForegroundPush(
        title: title,
        channelId: channelId is String ? channelId : null,
      ),
    );
  }

  Future<void> _stopListening() async {
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
  }
}
