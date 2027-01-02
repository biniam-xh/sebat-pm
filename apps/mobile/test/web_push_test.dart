import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/features/notifications/notifications_scope.dart';
import 'package:sebatpm/features/notifications/push_registrar.dart';
import 'package:sebatpm/features/settings/notification_prefs.dart';
import 'package:sebatpm/features/settings/settings_screen.dart';

class _WebRegistrar implements PushRegistrar {
  _WebRegistrar(this.device, {this.afterAsking = DevicePush.on});

  DevicePush device;
  final DevicePush afterAsking;
  int enableCalls = 0;

  @override
  Future<void> register(String uid) async {}

  @override
  Future<void> unregister() async {}

  @override
  Future<DevicePush> status() async => device;

  @override
  Future<DevicePush> enable() async {
    enableCalls++;
    return device = afterAsking;
  }
}

Future<void> _pumpSettings(WidgetTester tester, PushRegistrar push) async {
  await tester.pumpWidget(
    MaterialApp(
      home: NotificationsScope(
        registrar: push,
        child: SettingsScreen(
          uid: 'me',
          repository: FirestoreNotificationPrefsRepository(
            FakeFirebaseFirestore(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('T-031: web push', () {
    test('the browser answer maps to what Settings shows', () {
      expect(
        devicePushFor(supported: false, status: AuthorizationStatus.authorized),
        DevicePush.unsupported,
      );
      expect(
        devicePushFor(
          supported: true,
          status: AuthorizationStatus.notDetermined,
        ),
        DevicePush.needsPermission,
      );
      expect(
        devicePushFor(supported: true, status: AuthorizationStatus.denied),
        DevicePush.blocked,
      );
      expect(
        devicePushFor(supported: true, status: AuthorizationStatus.authorized),
        DevicePush.on,
      );
    });

    test('a push link opens a task first, else a channel', () {
      expect(
        pushDataFromLink(Uri.parse('https://x.app/?channel=default_general')),
        {'channelId': 'default_general'},
      );
      expect(
        pushDataFromLink(
          Uri.parse('https://x.app/?project=p1&task=t1&channel=c'),
        ),
        {'projectId': 'p1', 'taskId': 't1'},
      );
      expect(pushDataFromLink(Uri.parse('https://x.app/')), isEmpty);
      expect(pushDataFromLink(Uri.parse('https://x.app/?task=t1')), isEmpty);
    });

    testWidgets('the phone app shows no device row', (tester) async {
      await _pumpSettings(tester, _WebRegistrar(DevicePush.automatic));
      expect(find.byKey(const Key('device-push')), findsNothing);
    });

    testWidgets('turning notifications on from Settings', (tester) async {
      final push = _WebRegistrar(DevicePush.needsPermission);
      await _pumpSettings(tester, push);
      expect(find.text('Off for this device'), findsOneWidget);

      await tester.tap(find.byKey(const Key('device-push-enable')));
      await tester.pumpAndSettle();

      expect(push.enableCalls, 1);
      expect(find.text('On for this device'), findsOneWidget);
      expect(find.byKey(const Key('device-push-enable')), findsNothing);
    });

    testWidgets('a browser that cannot get pushes explains the Home Screen', (
      tester,
    ) async {
      await _pumpSettings(tester, _WebRegistrar(DevicePush.unsupported));
      expect(find.text('Not available in this browser'), findsOneWidget);
      expect(find.textContaining('Add to Home Screen'), findsOneWidget);
    });

    testWidgets('saying no shows how to undo it', (tester) async {
      final push = _WebRegistrar(
        DevicePush.needsPermission,
        afterAsking: DevicePush.blocked,
      );
      await _pumpSettings(tester, push);
      await tester.tap(find.byKey(const Key('device-push-enable')));
      await tester.pumpAndSettle();
      expect(find.text('Blocked for this device'), findsOneWidget);
    });
  });
}
