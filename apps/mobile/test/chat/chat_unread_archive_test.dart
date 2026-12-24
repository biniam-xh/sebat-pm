import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/chat_home_screen.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/chat_integration.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';

const me = ChatAuthor(uid: 'me', displayName: 'Mia');
const general = 'default_general';
const eng = 'default_eng';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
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
    await repo.createChannel(
      workspaceId: 'default',
      rawName: 'eng',
      author: const ChatAuthor(uid: 'bob', displayName: 'Bob'),
    );
  });

  Future<void> pumpChat(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatScope(
            repository: repo,
            workspaceId: TeamBootstrap.defaultTeamId,
            child: const ChatHomeScreen(author: me),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> post(String channelId, String body, {String author = 'bob'}) =>
      db.collection('channels').doc(channelId).collection('messages').add({
        'bodyMd': body,
        'authorId': author,
        'authorName': author == 'me' ? 'Mia' : 'Bob',
        'attachmentIds': <String>[],
        'attachments': <Object>[],
        'mentionIds': <String>[],
        // Ahead of the read baseline set when Chat opens.
        'createdAt': Timestamp.fromDate(
          DateTime.now().add(const Duration(seconds: 5)),
        ),
      });

  Future<void> openChannels(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Show channels'));
    await tester.pumpAndSettle();
  }

  group('T-026: unread messages', () {
    testWidgets('a channel with new messages shows a count until opened', (
      tester,
    ) async {
      await pumpChat(tester);
      await post(eng, 'Deploy is green');
      await post(eng, 'Who is on call?');
      await post(eng, 'Mine does not count', author: 'me');
      await settle(tester);

      // Collapsed list: the menu button carries the total.
      final total = tester.widget<Badge>(
        find.byKey(const ValueKey('unread-total')),
      );
      expect(total.isLabelVisible, isTrue);
      expect((total.label! as Text).data, '2');

      await openChannels(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('unread-$eng')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      final title = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('channel-$eng')),
          matching: find.text('#eng'),
        ),
      );
      expect(title.style?.fontWeight, FontWeight.w700);
      expect(find.byKey(const ValueKey('unread-$general')), findsNothing);

      await tester.tap(find.text('#eng'));
      await settle(tester);
      await openChannels(tester);
      expect(find.byKey(const ValueKey('unread-$eng')), findsNothing);
      final mark = await db
          .collection('users')
          .doc('me')
          .collection('channelReads')
          .doc(eng)
          .get();
      expect(mark.data()?['lastReadAt'], isA<Timestamp>());
    });

    testWidgets('history from before Chat was first opened is not unread', (
      tester,
    ) async {
      await db.collection('channels').doc(eng).collection('messages').add({
        'bodyMd': 'old',
        'authorId': 'bob',
        'createdAt': Timestamp.fromDate(DateTime(2020)),
      });
      await pumpChat(tester);
      await openChannels(tester);
      expect(find.byKey(const ValueKey('unread-$eng')), findsNothing);
    });
  });

  testWidgets('tapping the message box collapses the channel list', (
    tester,
  ) async {
    await pumpChat(tester);
    await openChannels(tester);
    expect(find.byTooltip('Create channel'), findsOneWidget);

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Create channel'), findsNothing);
    expect(find.byTooltip('Show channels'), findsOneWidget);
  });

  group('T-027: archive channels', () {
    testWidgets('archive hides the channel and makes it read-only; restore', (
      tester,
    ) async {
      await pumpChat(tester);
      await openChannels(tester);
      await tester.tap(find.text('#eng'));
      await settle(tester);

      await tester.tap(find.byTooltip('Channel menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive channel'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Archive'));
      await settle(tester);

      expect(
        (await db.collection('channels').doc(eng).get())['archived'],
        true,
      );
      expect(find.byKey(const ValueKey('archived-banner')), findsOneWidget);
      expect(find.byType(TextField), findsNothing);

      await openChannels(tester);
      expect(find.byKey(const ValueKey('channel-$eng')), findsNothing);
      await tester.tap(find.text('Show archived (1)'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('channel-$eng')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('channel-$eng')));
      await settle(tester);

      // Let the "archived" SnackBar leave; it sits over the banner.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore'));
      await settle(tester);
      expect(
        (await db.collection('channels').doc(eng).get())['archived'],
        false,
      );
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('#general has no archive option', (tester) async {
      await pumpChat(tester);
      expect(find.byTooltip('Channel menu'), findsNothing);
    });

    test('board updates are not posted to an archived channel', () async {
      await repo.setChannelArchived(eng, true);
      await FirestoreBoardChannelPoster(db).postStatusChange(
        channelId: eng,
        task: const TaskRef(
          projectId: 'p',
          taskId: 't',
          title: 'T',
          status: TaskStatus.done,
        ),
        fromStatus: TaskStatus.ready,
        toStatus: TaskStatus.done,
        actorUid: 'me',
        actorName: 'Mia',
      );
      final posts = await db
          .collection('channels')
          .doc(eng)
          .collection('messages')
          .get();
      expect(posts.docs, isEmpty);
    });
  });
}
