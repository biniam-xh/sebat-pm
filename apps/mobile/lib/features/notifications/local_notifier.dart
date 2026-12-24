import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Shows pushes as system notifications while the app is open. Android only
/// shows FCM notifications itself when the app is in the background.
abstract class LocalNotifier {
  /// Prepares the notification channel; [onTap] gets the push's data.
  Future<void> init(void Function(Map<String, String> data) onTap);

  Future<void> show({
    required String title,
    required String body,
    required Map<String, String> data,
  });
}

class DeviceLocalNotifier implements LocalNotifier {
  DeviceLocalNotifier([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  /// High importance so it pops up as a banner with sound. The Cloud
  /// Functions send background pushes on the same channel id.
  static const channel = AndroidNotificationChannel(
    'messages',
    'Messages and mentions',
    description: 'Mentions, task comments and standup reminders',
    importance: Importance.high,
  );

  final FlutterLocalNotificationsPlugin _plugin;
  var _ready = false;

  @override
  Future<void> init(void Function(Map<String, String> data) onTap) async {
    if (_ready) return;
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (response) {
        final data = decodePayload(response.payload);
        if (data.isNotEmpty) onTap(data);
      },
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(channel);
    _ready = true;
  }

  @override
  Future<void> show({
    required String title,
    required String body,
    required Map<String, String> data,
  }) async {
    final key = data['messageId'] ?? data['commentId'] ?? '$title$body';
    await _plugin.show(
      key.hashCode & 0x7fffffff,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      payload: jsonEncode(data),
    );
  }

  @visibleForTesting
  static Map<String, String> decodePayload(String? payload) {
    if (payload == null || payload.isEmpty) return const {};
    try {
      final raw = jsonDecode(payload);
      if (raw is! Map) return const {};
      return {
        for (final e in raw.entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
      };
    } on FormatException {
      return const {};
    }
  }
}
