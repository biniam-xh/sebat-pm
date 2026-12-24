import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/chat_home_screen.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';

const me = ChatAuthor(uid: 'me', displayName: 'Mia');
const standupChannel = 'default_standup';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late FakeFirebaseFirestore db;
  late FirestoreChatRepository repo;

  setUp(() async {
    db = FakeFirebaseFirestore();
    repo = FirestoreChatRepository(db);
    await TeamBootstrap(firestore: db).ensureReady();
  });

  test('T-015: bootstrap seeds the bot-owned #standup', () async {
    final doc = await db.collection('channels').doc(standupChannel).get();
    expect(doc.data()?['type'], 'standup');
    expect(doc.data()?['name'], 'standup');
    expect(doc.data()?['createdBy'], 'system');
  });

  test('T-015: StandupConfig round-trips and rejects bad data', () {
    const config = StandupConfig(
      enabled: true,
      hour: 8,
      minute: 5,
      timeZone: 'Africa/Addis_Ababa',
      days: [5, 1, 1],
      followUpMinutes: 30,
    );
    final map = config.toMap();
    expect(map['time'], '08:05');
    expect(map['days'], [1, 5]);
    final back = StandupConfig.fromMap(Map<String, dynamic>.from(map))!;
    expect(back.enabled, isTrue);
    expect((back.hour, back.minute), (8, 5));
    expect(back.timeZone, 'Africa/Addis_Ababa');
    expect(back.followUpMinutes, 30);

    expect(StandupConfig.fromMap(null), isNull);
    expect(StandupConfig.fromMap({'time': '25:00', 'timeZone': 'UTC'}), isNull);
    expect(StandupConfig.fromMap({'time': '09:00'}), isNull);
  });

  Future<void> pumpChat(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatScope(
            repository: repo,
            workspaceId: TeamBootstrap.defaultTeamId,
            child: ChatHomeScreen(
              author: me,
              localTimeZone: () async => 'America/Chicago',
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> openStandup(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Show channels'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '#standup'));
    await settle(tester);
  }

  testWidgets('T-015: turn the bot on with a time, days and follow-up', (
    tester,
  ) async {
    await pumpChat(tester);
    await openStandup(tester);

    final button = find.byKey(const ValueKey('standup-settings'));
    expect(find.descendant(of: button, matching: find.text('Off')), findsOne);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.text('Time zone: America/Chicago'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('standup-enabled')));
    await tester.tap(find.widgetWithText(FilterChip, 'Fri'));
    await tester.pump();
    expect(find.text('Pick at least one day.'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('standup-follow-up')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 minutes').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);

    final stored = (await db.collection('standupConfig').doc('default').get())
        .data()!;
    expect(stored['enabled'], isTrue);
    expect(stored['time'], '09:30');
    expect(stored['timeZone'], 'America/Chicago');
    expect(stored['days'], [1, 2, 3, 4]);
    expect(stored['followUpMinutes'], 30);
    expect(stored['updatedBy'], 'me');
    expect(find.text('Standup scheduled for 9:30 AM.'), findsOneWidget);
    expect(
      find.descendant(of: button, matching: find.text('9:30 AM')),
      findsOne,
    );
  });

  testWidgets('T-015: no days cannot be saved', (tester) async {
    await pumpChat(tester);
    await openStandup(tester);
    await tester.tap(find.byKey(const ValueKey('standup-settings')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('standup-enabled')));
    for (final day in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri']) {
      await tester.tap(find.widgetWithText(FilterChip, day));
    }
    await tester.pump();

    expect(find.text('Pick at least one day.'), findsOneWidget);
    final save = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Save'),
    );
    expect(save.onPressed, isNull);
  });

  testWidgets('T-015: bot posts show the date label and cannot be deleted', (
    tester,
  ) async {
    final messages = db
        .collection('channels')
        .doc(standupChannel)
        .collection('messages');
    final now = DateTime.now();
    await messages.doc('kick').set({
      'bodyMd': "**📅 Thursday, 24 December 2026**\n\nIt's standup time!",
      'authorId': standupBotUid,
      'authorName': 'Standup bot',
      'attachmentIds': <String>[],
      'attachments': <Object>[],
      'mentionIds': ['me', 'bob'],
      'standup': {
        'runId': 'default_2026-12-24',
        'kind': 'kickoff',
        'date': '2026-12-24',
        'dateLabel': 'Thursday, 24 December 2026',
      },
      'createdAt': Timestamp.fromDate(
        now.subtract(const Duration(minutes: 20)),
      ),
    });
    await messages.doc('follow').set({
      'bodyMd':
          "[@Bob](mention:bob), we haven't heard from you yet. Please post "
          'your standup update for today in one message.',
      'authorId': standupBotUid,
      'authorName': 'Standup bot',
      'attachmentIds': <String>[],
      'attachments': <Object>[],
      'mentionIds': ['bob'],
      'standup': {
        'runId': 'default_2026-12-24',
        'kind': 'followup',
        'date': '2026-12-24',
        'dateLabel': 'Thursday, 24 December 2026',
      },
      'createdAt': Timestamp.fromDate(now),
    });

    await pumpChat(tester);
    await openStandup(tester);

    // One date label, above the kickoff only.
    expect(find.byKey(const ValueKey('standup-date')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('standup-date')),
        matching: find.text('Thursday, 24 December 2026'),
      ),
      findsOneWidget,
    );
    expect(find.text('Standup bot'), findsNWidgets(2));
    expect(find.text('APP'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('message-kick')), findsNothing);
  });

  test('a person cannot fake a bot post', () async {
    await db
        .collection('channels')
        .doc(standupChannel)
        .collection('messages')
        .doc('fake')
        .set({
          'bodyMd': 'hi',
          'authorId': 'me',
          'standup': {'runId': 'x', 'kind': 'kickoff', 'date': '2026-12-24'},
          'createdAt': Timestamp.now(),
        });
    final list = await repo.watchMessages(standupChannel).first;
    expect(list.single.standup, isNull);
  });
}
