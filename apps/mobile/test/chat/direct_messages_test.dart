import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/chat_home_screen.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/chat_integration.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';
import '../support/team_seed.dart';

const mia = ChatAuthor(uid: 'mia', displayName: 'Mia');
const bob = ChatMember(uid: 'bob', displayName: 'Bob');
const dmId = 'dm_bob_mia';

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
    for (final (uid, name) in [('mia', 'Mia'), ('bob', 'Bob'), ('cy', 'Cy')]) {
      await seedMember(db, uid: uid, name: name);
    }
  });

  group('T-029: direct messages data', () {
    test('ids pair the two members in a fixed order', () {
      expect(DirectMessages.idFor('mia', 'bob'), dmId);
      expect(DirectMessages.idFor('bob', 'mia'), dmId);
      expect(DirectMessages.membersOf('mia', 'bob'), ['bob', 'mia']);
    });

    test('opening twice, from either side, gives one conversation', () async {
      final first = await repo.openDirectMessage(
        workspaceId: 'default',
        me: mia,
        other: bob,
      );
      expect(first.id, dmId);
      expect(first.isDirect, isTrue);
      expect(first.members, ['bob', 'mia']);
      expect(first.titleFor('mia'), 'Bob');
      expect(first.titleFor('bob'), 'Mia');
      expect(first.canArchive, isFalse);

      final again = await repo.openDirectMessage(
        workspaceId: 'default',
        me: const ChatAuthor(uid: 'bob', displayName: 'Bob'),
        other: const ChatMember(uid: 'mia', displayName: 'Mia'),
      );
      expect(again.id, dmId);
      expect(
        (await db.doc('channels/$dmId').get()).data()?['createdBy'],
        'mia',
      );
    });

    test('you cannot message yourself', () {
      expect(
        repo.openDirectMessage(
          workspaceId: 'default',
          me: mia,
          other: const ChatMember(uid: 'mia', displayName: 'Mia'),
        ),
        throwsA(isA<ChatException>()),
      );
    });

    test('only members see a direct message in their list', () async {
      await repo.openDirectMessage(workspaceId: 'default', me: mia, other: bob);

      final miaList = await repo
          .watchChannels('default', memberUid: 'mia')
          .first;
      expect(miaList.map((c) => c.id), contains(dmId));
      expect(miaList.last.id, dmId, reason: 'after the channels');

      final cyList = await repo.watchChannels('default', memberUid: 'cy').first;
      expect(cyList.map((c) => c.id), isNot(contains(dmId)));

      // Projects' channel picker never offers direct messages.
      final public = await repo.watchChannels('default').first;
      expect(public.any((c) => c.isDirect), isFalse);
      final refs = await FirestoreChannelDirectory(
        db,
        repo,
      ).watchChannels('default').first;
      expect(refs.map((r) => r.channelId), isNot(contains(dmId)));
    });
  });

  group('T-029: direct messages screen', () {
    Future<void> pumpChat(
      WidgetTester tester, {
      ChatAuthor author = mia,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatScope(
              repository: repo,
              workspaceId: TeamBootstrap.defaultTeamId,
              child: ChatHomeScreen(author: author),
            ),
          ),
        ),
      );
      await settle(tester);
    }

    testWidgets('start a conversation from the channel list and send', (
      tester,
    ) async {
      await pumpChat(tester);
      await tester.tap(find.byTooltip('Show channels'));
      await tester.pumpAndSettle();

      expect(find.text('Direct messages'), findsOneWidget);
      await tester.tap(find.byTooltip('New direct message'));
      await settle(tester);

      // Everyone but me, filterable by name.
      expect(find.byKey(const ValueKey('dm-member-mia')), findsNothing);
      expect(find.byKey(const ValueKey('dm-member-cy')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('dm-search')), 'bo');
      await settle(tester);
      expect(find.byKey(const ValueKey('dm-member-cy')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('dm-member-bob')));
      await settle(tester);
      await tester.pumpAndSettle();

      expect(
        find.text('This is the start of your conversation with Bob.'),
        findsOneWidget,
      );
      expect(find.text('Message Bob'), findsOneWidget);
      expect(find.byTooltip('Channel menu'), findsNothing);

      await tester.enterText(find.byType(TextField).last, 'Lunch?');
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await settle(tester);

      final sent = await db.collection('channels/$dmId/messages').get();
      expect(sent.docs.single.data()['bodyMd'], 'Lunch?');

      await tester.tap(find.byTooltip('Show channels'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('channel-$dmId')), findsOneWidget);
    });

    testWidgets('new messages from the other member show as unread', (
      tester,
    ) async {
      await repo.openDirectMessage(workspaceId: 'default', me: mia, other: bob);
      await pumpChat(tester);
      await db.collection('channels/$dmId/messages').add({
        'bodyMd': 'Got a minute?',
        'authorId': 'bob',
        'authorName': 'Bob',
        'attachmentIds': <String>[],
        'attachments': <Object>[],
        'mentionIds': <String>[],
        'createdAt': Timestamp.fromDate(
          DateTime.now().add(const Duration(seconds: 5)),
        ),
      });
      await settle(tester);

      await tester.tap(find.byTooltip('Show channels'));
      await tester.pumpAndSettle();
      final tile = find.byKey(const ValueKey('channel-$dmId'));
      expect(
        find.descendant(of: tile, matching: find.text('Bob')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('unread-$dmId')), findsOneWidget);

      await tester.tap(tile);
      await settle(tester);
      await tester.tap(find.byTooltip('Show channels'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('unread-$dmId')), findsNothing);
    });
  });
}
