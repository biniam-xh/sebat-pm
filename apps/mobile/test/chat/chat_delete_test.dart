import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/chat_home_screen.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';

const me = ChatAuthor(uid: 'me', displayName: 'Mia');
const general = 'default_general';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('T-024: ChatMessage.canBeDeletedBy', () {
    final now = DateTime(2026, 12, 24, 12);
    ChatMessage message({
      String author = 'me',
      Duration age = const Duration(minutes: 5),
      BoardEvent? boardEvent,
    }) => ChatMessage(
      id: 'm',
      bodyMd: 'hi',
      authorId: author,
      createdAt: now.subtract(age),
      boardEvent: boardEvent,
    );

    test('own message inside the hour can be deleted', () {
      expect(message().canBeDeletedBy('me', now: now), isTrue);
      expect(
        message(
          age: const Duration(minutes: 59),
        ).canBeDeletedBy('me', now: now),
        isTrue,
      );
    });

    test('not after an hour, not by others, not app posts', () {
      expect(
        message(age: const Duration(hours: 1)).canBeDeletedBy('me', now: now),
        isFalse,
      );
      expect(message(author: 'bob').canBeDeletedBy('me', now: now), isFalse);
      expect(message().canBeDeletedBy(null, now: now), isFalse);
      expect(
        message(
          boardEvent: const BoardEvent(
            projectId: 'p',
            taskId: 't',
            toStatus: TaskStatus.done,
          ),
        ).canBeDeletedBy('me', now: now),
        isFalse,
      );
    });
  });

  group('T-024: deleting in the channel', () {
    late FakeFirebaseFirestore db;
    late FirestoreChatRepository repo;

    setUp(() async {
      db = FakeFirebaseFirestore();
      repo = FirestoreChatRepository(db);
      await TeamBootstrap(firestore: db).ensureReady();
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

    Future<void> addMessage(
      String id,
      String body, {
      String author = 'me',
      Duration age = Duration.zero,
    }) => db
        .collection('channels')
        .doc(general)
        .collection('messages')
        .doc(id)
        .set({
          'bodyMd': body,
          'authorId': author,
          'authorName': author == 'me' ? 'Mia' : 'Bob',
          'attachmentIds': <String>[],
          'attachments': <Object>[],
          'mentionIds': <String>[],
          'createdAt': Timestamp.fromDate(DateTime.now().subtract(age)),
        });

    testWidgets('long-press, delete and confirm removes my message', (
      tester,
    ) async {
      await addMessage('m1', 'Oops, wrong channel');
      await pumpChat(tester);
      expect(find.text('Oops, wrong channel'), findsOneWidget);

      await tester.longPress(find.byKey(const ValueKey('message-m1')));
      await settle(tester);
      await tester.tap(find.text('Delete message'));
      await settle(tester);
      expect(find.text('Delete message?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await settle(tester);

      expect(find.text('Oops, wrong channel'), findsNothing);
      final stored = await db
          .collection('channels')
          .doc(general)
          .collection('messages')
          .doc('m1')
          .get();
      expect(stored.exists, isFalse);
    });

    testWidgets('cancel keeps the message', (tester) async {
      await addMessage('m1', 'Keep me');
      await pumpChat(tester);

      await tester.longPress(find.byKey(const ValueKey('message-m1')));
      await settle(tester);
      await tester.tap(find.text('Delete message'));
      await settle(tester);
      await tester.tap(find.text('Cancel'));
      await settle(tester);

      expect(find.text('Keep me'), findsOneWidget);
    });

    testWidgets("old messages and other people's have no delete action", (
      tester,
    ) async {
      await addMessage(
        'old',
        'From this morning',
        age: const Duration(hours: 2),
      );
      await addMessage('bob', 'Hello from Bob', author: 'bob');
      await pumpChat(tester);

      expect(find.byKey(const ValueKey('message-old')), findsNothing);
      expect(find.byKey(const ValueKey('message-bob')), findsNothing);
      await tester.longPress(find.text('Hello from Bob'));
      await settle(tester);
      expect(find.text('Delete message'), findsNothing);
    });
  });
}
