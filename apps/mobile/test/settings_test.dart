import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/app/app.dart';
import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/chat_home_screen.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';
import 'package:sebatpm/features/settings/notification_prefs.dart';
import 'package:sebatpm/features/settings/settings_screen.dart';

import 'fake_auth_repository.dart';
import 'support/team_seed.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

RadioListTile<NotificationLevel> radio(WidgetTester tester, String key) =>
    tester.widget<RadioListTile<NotificationLevel>>(find.byKey(Key(key)));

bool isChosen(WidgetTester tester, String key) =>
    RadioGroup.maybeOf<NotificationLevel>(
      tester.element(find.byKey(Key(key))),
    )?.groupValue ==
    radio(tester, key).value;

void main() {
  group('T-028: notification settings', () {
    test('unset or unknown levels mean all messages', () {
      expect(NotificationLevel.parse(null), NotificationLevel.all);
      expect(NotificationLevel.parse('loud'), NotificationLevel.all);
      expect(NotificationLevel.parse('mentions'), NotificationLevel.mentions);
      expect(NotificationLevel.mentions.wire, 'mentions');
    });

    testWidgets('all messages is the default; switching saves it', (
      tester,
    ) async {
      final db = FakeFirebaseFirestore();
      final prefs = FirestoreNotificationPrefsRepository(db);
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(
            uid: 'me',
            repository: prefs,
            displayName: 'Mia',
            email: 'mia@example.com',
          ),
        ),
      );
      await settle(tester);

      expect(find.text('Mia'), findsOneWidget);
      expect(find.text('mia@example.com'), findsOneWidget);
      expect(isChosen(tester, 'notify-all'), isTrue);
      expect(isChosen(tester, 'notify-mentions'), isFalse);

      await tester.tap(find.byKey(const Key('notify-mentions')));
      await settle(tester);

      expect(
        (await db.doc('users/me').get()).data()?['notifyLevel'],
        'mentions',
      );
      expect(isChosen(tester, 'notify-mentions'), isTrue);

      await tester.tap(find.byKey(const Key('notify-all')));
      await settle(tester);
      expect((await db.doc('users/me').get()).data()?['notifyLevel'], 'all');
    });

    testWidgets('the app bar opens settings with the saved choice', (
      tester,
    ) async {
      final auth = FakeAuthRepository.signedIn();
      addTearDown(auth.dispose);
      final db = FakeFirebaseFirestore();
      final uid = auth.currentUser!.uid;
      await seedTester(db, uid: uid, profile: {'notifyLevel': 'mentions'});

      await tester.pumpWidget(SebatPmApp(authRepository: auth, firestore: db));
      await settle(tester);

      await tester.tap(find.byTooltip('Settings'));
      await settle(tester);

      expect(find.text('Notifications'), findsOneWidget);
      expect(isChosen(tester, 'notify-mentions'), isTrue);
    });

    testWidgets('chat reports the channel on screen and clears it on leave', (
      tester,
    ) async {
      final db = FakeFirebaseFirestore();
      await TeamBootstrap(firestore: db).ensureReady();
      final visible = ValueNotifier<String?>(null);
      addTearDown(visible.dispose);
      final show = ValueNotifier(true);
      addTearDown(show.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatScope(
              repository: FirestoreChatRepository(db),
              workspaceId: TeamBootstrap.defaultTeamId,
              visibleChannel: visible,
              child: ValueListenableBuilder<bool>(
                valueListenable: show,
                builder: (_, on, _) => on
                    ? const ChatHomeScreen(
                        author: ChatAuthor(uid: 'me', displayName: 'Mia'),
                      )
                    : const SizedBox(),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      expect(visible.value, 'default_general');

      show.value = false;
      await settle(tester);
      expect(visible.value, isNull);
    });
  });
}
