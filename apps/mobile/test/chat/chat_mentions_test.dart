import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/app/app.dart';
import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/chat_home_screen.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';
import 'package:sebatpm/features/notifications/push_registrar.dart';

import '../fake_auth_repository.dart';
import '../support/team_seed.dart';

const me = ChatAuthor(uid: 'me', displayName: 'Mia');
const general = 'default_general';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

class FakePushRegistrar implements PushRegistrar {
  final registered = <String>[];
  int unregisterCalls = 0;

  @override
  Future<void> register(String uid) async => registered.add(uid);

  @override
  Future<void> unregister() async => unregisterCalls++;

  /// What [status] reports; the phone app's default.
  DevicePush device = DevicePush.automatic;
  int enableCalls = 0;

  @override
  Future<DevicePush> status() async => device;

  @override
  Future<DevicePush> enable() async {
    enableCalls++;
    device = DevicePush.on;
    return device;
  }
}

void main() {
  group('MentionText.encode', () {
    test('turns picked @names into mention links and collects uids', () {
      final r = MentionText.encode('hi @Ann Lee and @Bob, see @Ann Lee', {
        'u1': 'Ann Lee',
        'u2': 'Bob',
        'u3': 'Cara',
      });
      expect(
        r.bodyMd,
        'hi [@Ann Lee](mention:u1) and [@Bob](mention:u2), '
        'see [@Ann Lee](mention:u1)',
      );
      expect(
        r.mentionIds,
        unorderedEquals(['u1', 'u2']),
        reason: 'Cara was picked then deleted from the text',
      );
    });

    test('longest name wins when one name prefixes another', () {
      final r = MentionText.encode('@Ann Lee', {'a': 'Ann', 'b': 'Ann Lee'});
      expect(r.bodyMd, '[@Ann Lee](mention:b)');
      expect(r.mentionIds, ['b']);
    });

    test('brackets in names cannot break the markdown link', () {
      final r = MentionText.encode('@x](evil)', {'u': 'x](evil)'});
      expect(r.bodyMd, '[@xevil](mention:u)');
    });

    test('a picked name does not match inside a longer word', () {
      final r = MentionText.encode('@Annabel and @Ann', {'a': 'Ann'});
      expect(r.bodyMd, '@Annabel and [@Ann](mention:a)');
    });

    test('plain text without picks is unchanged', () {
      final r = MentionText.encode('email me@site.com', const {});
      expect(r.bodyMd, 'email me@site.com');
      expect(r.mentionIds, isEmpty);
    });
  });

  group('MentionText.activeQuery', () {
    test('detects an @query at the cursor', () {
      expect(MentionText.activeQuery('hey @an', 7), 'an');
      expect(MentionText.activeQuery('@', 1), '');
      expect(MentionText.activeQuery('hi @Ann L', 9), 'Ann L');
    });

    test('ignores emails, newlines and long runs', () {
      expect(MentionText.activeQuery('me@site', 7), isNull);
      expect(MentionText.activeQuery('@a\nb', 4), isNull);
      expect(MentionText.activeQuery('@a b c', 6), isNull);
      expect(MentionText.activeQuery('no at sign', 5), isNull);
    });
  });

  test('suggestions: prefix matches first, excludes me, limited', () {
    const members = [
      ChatMember(uid: 'me', displayName: 'Mia'),
      ChatMember(uid: '1', displayName: 'Ann Lee'),
      ChatMember(uid: '2', displayName: 'Joanna'),
      ChatMember(uid: '3', displayName: 'Bob'),
    ];
    final s = MentionText.suggestions(members, 'an', excludeUid: 'me');
    expect(s.map((m) => m.displayName), ['Ann Lee', 'Joanna']);
    expect(
      MentionText.suggestions(members, '', excludeUid: 'me', limit: 2),
      hasLength(2),
    );
  });

  group('screen', () {
    late FakeFirebaseFirestore db;
    late FirestoreChatRepository repo;

    setUp(() async {
      db = FakeFirebaseFirestore();
      repo = FirestoreChatRepository(db);
      await TeamBootstrap(firestore: db).ensureReady();
      await seedMember(db, uid: 'me', name: 'Mia');
      await seedMember(db, uid: 'ann', name: 'Ann Lee');
      await seedMember(db, uid: 'bob', name: 'Bob');
    });

    Future<void> pumpChat(
      WidgetTester tester, {
      ValueNotifier<String?>? requests,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatScope(
              repository: repo,
              workspaceId: TeamBootstrap.defaultTeamId,
              openChannelRequests: requests,
              child: const ChatHomeScreen(author: me),
            ),
          ),
        ),
      );
      await settle(tester);
    }

    testWidgets('type @, pick a member, send: stored with mentionIds', (
      tester,
    ) async {
      await pumpChat(tester);

      await tester.enterText(find.byType(TextField), 'hey @an');
      await settle(tester);
      expect(find.widgetWithText(ListTile, 'Ann Lee'), findsOneWidget);
      expect(
        find.widgetWithText(ListTile, 'Mia'),
        findsNothing,
        reason: 'cannot mention yourself',
      );

      await tester.tap(find.widgetWithText(ListTile, 'Ann Lee'));
      await settle(tester);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'hey @Ann Lee ');

      await tester.enterText(
        find.byType(TextField),
        '${field.controller!.text}ship it',
      );
      await settle(tester);
      await tester.tap(find.widgetWithIcon(IconButton, Icons.send));
      await settle(tester);

      final stored = await db.collection('channels/$general/messages').get();
      final data = stored.docs.single.data();
      expect(data['bodyMd'], 'hey [@Ann Lee](mention:ann) ship it');
      expect(data['mentionIds'], ['ann']);
      // Rendered as "@Ann Lee", not as raw markdown.
      expect(find.textContaining('mention:', findRichText: true), findsNothing);
      expect(
        find.textContaining('@Ann Lee', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('messages that mention me are marked', (tester) async {
      await pumpChat(tester);
      await FirestoreChatRepository(db).sendMessage(
        channelId: general,
        bodyMd: 'ping [@Mia](mention:me)',
        author: const ChatAuthor(uid: 'bob', displayName: 'Bob'),
        mentionIds: ['me'],
      );
      await FirestoreChatRepository(db).sendMessage(
        channelId: general,
        bodyMd: 'unrelated',
        author: const ChatAuthor(uid: 'bob', displayName: 'Bob'),
      );
      await settle(tester);

      expect(find.byKey(const ValueKey('mentions-me')), findsOneWidget);
    });

    testWidgets('an open-channel request selects that channel', (tester) async {
      await repo.createChannel(
        workspaceId: 'default',
        rawName: 'eng',
        author: me,
      );
      final requests = ValueNotifier<String?>(null);
      await pumpChat(tester, requests: requests);
      expect(find.text('Message #general'), findsOneWidget);

      requests.value = 'default_eng';
      await settle(tester);

      expect(find.text('Message #eng'), findsOneWidget);
      expect(requests.value, isNull, reason: 'request is consumed');
    });
  });

  testWidgets('app registers push on sign-in and unregisters on sign-out', (
    tester,
  ) async {
    final auth = FakeAuthRepository.signedIn(uid: 'u42');
    addTearDown(auth.dispose);
    final push = FakePushRegistrar();
    final db = FakeFirebaseFirestore();
    await seedTester(db, uid: 'u42');

    await tester.pumpWidget(
      SebatPmApp(authRepository: auth, firestore: db, pushRegistrar: push),
    );
    await settle(tester);
    expect(push.registered, ['u42']);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('settings-sign-out')),
      100,
    );
    await tester.tap(find.byKey(const Key('settings-sign-out')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-sign-out')));
    await settle(tester);
    expect(push.unregisterCalls, 1);
    expect(auth.signOutCalls, 1);
  });
}
