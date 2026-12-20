import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/chat_home_screen.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';

const me = ChatAuthor(uid: 'me', displayName: 'Mia');

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late FakeFirebaseFirestore db;
  late FirestoreChatRepository repo;

  Future<void> pumpChat(WidgetTester tester, {ChatAuthor? author = me}) async {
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

  setUp(() async {
    db = FakeFirebaseFirestore();
    repo = FirestoreChatRepository(db);
    await TeamBootstrap(firestore: db).ensureReady();
  });

  testWidgets('T-014: #general is listed and selected by default',
      (tester) async {
    await pumpChat(tester);

    final generalTile = tester.widget<ListTile>(
      find.widgetWithText(ListTile, '#general'),
    );
    expect(generalTile.selected, isTrue);
    expect(find.text('Message #general'), findsOneWidget);
    expect(find.text('No messages in #general yet.'), findsOneWidget);
  });

  testWidgets('T-014: create a channel from the dialog and open it',
      (tester) async {
    await pumpChat(tester);

    await tester.tap(find.byTooltip('Create channel'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Design Team');
    await tester.pump();
    expect(find.text('Will be created as #design-team'), findsOneWidget);

    await tester.tap(find.text('Create'));
    await settle(tester);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ListTile, '#design-team'), findsOneWidget);
    expect(find.text('Message #design-team'), findsOneWidget);
  });

  testWidgets('T-014: duplicate channel name shows an error in the dialog',
      (tester) async {
    await pumpChat(tester);

    await tester.tap(find.byTooltip('Create channel'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'general');
    await tester.tap(find.text('Create'));
    await settle(tester);

    expect(find.text('#general already exists.'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('T-018: send a markdown message; it appears and renders',
      (tester) async {
    await pumpChat(tester);

    final sendButton = find.widgetWithIcon(IconButton, Icons.send);
    expect(tester.widget<IconButton>(sendButton).onPressed, isNull,
        reason: 'empty composer cannot send');

    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(tester.widget<IconButton>(sendButton).onPressed, isNull,
        reason: 'whitespace-only composer cannot send');

    await tester.enterText(find.byType(TextField), 'Ship it **today**');
    await tester.pump();
    await tester.tap(sendButton);
    await settle(tester);

    expect(find.text('Mia'), findsOneWidget);
    // Markdown is rendered: the bold span exists, the asterisks do not.
    expect(find.textContaining('**', findRichText: true), findsNothing);
    expect(find.textContaining('today', findRichText: true), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, isEmpty, reason: 'composer clears');
  });

  testWidgets('T-018: messages from another member appear without refresh',
      (tester) async {
    await pumpChat(tester);

    await FirestoreChatRepository(db).sendMessage(
      channelId: 'default_general',
      bodyMd: 'first',
      author: const ChatAuthor(uid: 'bob', displayName: 'Bob'),
    );
    await FirestoreChatRepository(db).sendMessage(
      channelId: 'default_general',
      bodyMd: 'second',
      author: const ChatAuthor(uid: 'bob', displayName: 'Bob'),
    );
    await settle(tester);

    final first = tester.getTopLeft(find.textContaining('first', findRichText: true));
    final second = tester.getTopLeft(find.textContaining('second', findRichText: true));
    expect(first.dy, lessThan(second.dy), reason: 'oldest message on top');
  });

  testWidgets('signed-out view cannot create channels or send',
      (tester) async {
    await pumpChat(tester, author: null);

    expect(find.byTooltip('Create channel'), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
  });

  test('Chat does not import Projects (feature boundary)', () {
    final chatDir = Directory('lib/features/chat');
    final offenders = chatDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where(
          (f) => RegExp(r"^import\s+'[^']*features/projects", multiLine: true)
              .hasMatch(f.readAsStringSync()),
        )
        .map((f) => f.path)
        .toList();
    expect(offenders, isEmpty);
  });
}
