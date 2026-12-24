import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';

const alice = ChatAuthor(uid: 'alice', displayName: 'Alice');
const bob = ChatAuthor(uid: 'bob', displayName: 'Bob');

/// The fake stamps serverTimestamp with the local clock; space sends so
/// timestamps are distinct and order is deterministic.
Future<void> tick() => Future<void>.delayed(const Duration(milliseconds: 2));

void main() {
  late FakeFirebaseFirestore db;
  late FirestoreChatRepository repo;

  setUp(() async {
    db = FakeFirebaseFirestore();
    repo = FirestoreChatRepository(db);
    await TeamBootstrap(firestore: db).ensureReady();
  });

  group('T-005 bootstrap', () {
    test(
      'run twice and concurrently: one Sebat workspace, one #general',
      () async {
        final again = await TeamBootstrap(firestore: db).ensureReady();
        expect(again.seeded, isFalse);
        await Future.wait([
          TeamBootstrap(firestore: db).ensureReady(),
          TeamBootstrap(firestore: db).ensureReady(),
        ]);
        expect((await db.collection('workspaces').get()).docs, hasLength(1));
        expect((await db.collection('channels').get()).docs, hasLength(2));
      },
    );

    test(
      'a second workspace does not take over the default #general',
      () async {
        await TeamBootstrap(teamId: 'ws2', firestore: db).ensureReady();
        final defaultGeneral = await db
            .collection('channels')
            .doc('default_general')
            .get();
        expect(defaultGeneral.data()?['workspaceId'], 'default');
        final ws2General = await db
            .collection('channels')
            .doc('ws2_general')
            .get();
        expect(ws2General.data()?['workspaceId'], 'ws2');
      },
    );
  });

  group('T-014 channels', () {
    test(
      'lists #general, then #standup, then channels by name, per workspace',
      () async {
        await repo.createChannel(
          workspaceId: 'default',
          rawName: 'eng',
          author: alice,
        );
        await repo.createChannel(
          workspaceId: 'default',
          rawName: 'Design Team',
          author: bob,
        );
        await TeamBootstrap(teamId: 'ws2', firestore: db).ensureReady();

        final channels = await repo.watchChannels('default').first;
        expect(channels.map((c) => c.name), [
          'general',
          'standup',
          'design-team',
          'eng',
        ]);
        expect(channels.first.type, ChannelType.general);
        expect(channels.last.createdBy, 'alice');
      },
    );

    test('a channel created by one member is visible to another', () async {
      // Two repositories over the same database stand in for two clients.
      final bobsView = FirestoreChatRepository(db).watchChannels('default');
      await repo.createChannel(
        workspaceId: 'default',
        rawName: 'random',
        author: alice,
      );
      expect(
        bobsView,
        emitsThrough(
          predicate<List<Channel>>((cs) => cs.any((c) => c.name == 'random')),
        ),
      );
    });

    test('rejects duplicate names after normalizing', () async {
      await repo.createChannel(
        workspaceId: 'default',
        rawName: 'design',
        author: alice,
      );
      expect(
        () => repo.createChannel(
          workspaceId: 'default',
          rawName: '#Design',
          author: bob,
        ),
        throwsA(isA<ChatException>()),
      );
      expect(
        () => repo.createChannel(
          workspaceId: 'default',
          rawName: 'general',
          author: bob,
        ),
        throwsA(isA<ChatException>()),
      );
    });

    test('rejects invalid names', () async {
      for (final bad in ['', '   ', 'no!pe', 'x' * 41]) {
        expect(
          () => repo.createChannel(
            workspaceId: 'default',
            rawName: bad,
            author: alice,
          ),
          throwsA(isA<ChatException>()),
          reason: 'name "$bad"',
        );
      }
    });
  });

  group('T-018 messages', () {
    const general = 'default_general';

    test('messages arrive in chronological order with author', () async {
      for (final body in ['one', 'two', 'three']) {
        await repo.sendMessage(channelId: general, bodyMd: body, author: alice);
        await tick();
      }
      final messages = await repo.watchMessages(general).first;
      expect(messages.map((m) => m.bodyMd), ['one', 'two', 'three']);
      expect(messages.first.authorId, 'alice');
      expect(messages.first.authorName, 'Alice');
      expect(messages.every((m) => m.createdAt != null), isTrue);
    });

    test("one member's message reaches another member's stream", () async {
      final bobsView = FirestoreChatRepository(db).watchMessages(general);
      await repo.sendMessage(
        channelId: general,
        bodyMd: 'hi **team**',
        author: alice,
      );
      expect(
        bobsView,
        emitsThrough(
          predicate<List<ChatMessage>>(
            (ms) => ms.any((m) => m.bodyMd == 'hi **team**'),
          ),
        ),
      );
    });

    test(
      'empty or whitespace-only messages are rejected and not stored',
      () async {
        for (final body in ['', '   ', '\n\t']) {
          expect(
            () =>
                repo.sendMessage(channelId: general, bodyMd: body, author: bob),
            throwsA(isA<ChatException>()),
          );
        }
        final stored = await db.collection('channels/$general/messages').get();
        expect(stored.docs, isEmpty);
      },
    );

    test('keeps only the most recent messages when limited', () async {
      for (var i = 0; i < 5; i++) {
        await repo.sendMessage(channelId: general, bodyMd: 'm$i', author: bob);
        await tick();
      }
      final messages = await repo.watchMessages(general, limit: 3).first;
      expect(messages.map((m) => m.bodyMd), ['m2', 'm3', 'm4']);
    });
  });
}
