import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/app/app.dart';
import 'package:sebatpm/app/app_mode.dart';
import 'package:sebatpm/app/app_shell.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/firebase_options.dart';

import 'fake_auth_repository.dart';
import 'support/team_seed.dart';

void main() {
  testWidgets('signed-out cold start shows Google sign-in', (tester) async {
    final auth = FakeAuthRepository.signedOut();
    addTearDown(auth.dispose);

    await tester.pumpWidget(SebatPmApp(authRepository: auth));
    await tester.pump();

    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('#general'), findsNothing);
  });

  testWidgets('cold start signed-in shows Chat mode by default', (
    tester,
  ) async {
    final auth = FakeAuthRepository.signedIn();
    addTearDown(auth.dispose);
    final db = FakeFirebaseFirestore();
    await seedTester(db);

    await tester.pumpWidget(SebatPmApp(authRepository: auth, firestore: db));
    // Let bootstrap seed #general and the channel stream deliver it.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('SebatPM'), findsOneWidget);
    expect(find.text('#general'), findsWidgets);
    expect(find.byTooltip('Show channels'), findsOneWidget);
    expect(find.text('Projects'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(find.byTooltip('Sign out'), findsNothing);
  });

  testWidgets('sign out from settings returns to sign-in screen', (
    tester,
  ) async {
    final auth = FakeAuthRepository.signedIn();
    addTearDown(auth.dispose);
    final db = FakeFirebaseFirestore();
    await seedTester(db);

    await tester.pumpWidget(SebatPmApp(authRepository: auth, firestore: db));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('settings-sign-out')),
      100,
    );
    await tester.tap(find.byKey(const Key('settings-sign-out')));
    await tester.pumpAndSettle();

    // Cancel keeps the member signed in.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(auth.signOutCalls, 0);

    await tester.tap(find.byKey(const Key('settings-sign-out')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-sign-out')));
    await tester.pumpAndSettle();

    expect(auth.signOutCalls, 1);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('#general'), findsNothing);
  });

  testWidgets('mode switch shows Projects', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AppShell()));

    await tester.tap(find.text('Projects'));
    await tester.pumpAndSettle();

    // No Firestore here, so Projects shows its not-connected state.
    expect(find.text('Projects are not connected.'), findsOneWidget);
    expect(find.text('Chat is not connected.'), findsNothing);
  });

  testWidgets('signed-in app wires Projects: create is offered', (
    tester,
  ) async {
    final auth = FakeAuthRepository.signedIn();
    addTearDown(auth.dispose);
    final db = FakeFirebaseFirestore();
    await seedTester(db);
    await tester.pumpWidget(SebatPmApp(authRepository: auth, firestore: db));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.tap(find.text('Projects'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('No projects yet.'), findsOneWidget);
    expect(find.text('New project'), findsOneWidget);
  });

  testWidgets('AppShell can start on Projects when requested', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: AppShell(initialMode: AppMode.projects)),
    );

    expect(find.text('Projects are not connected.'), findsOneWidget);
  });

  test('TaskStatus wire names match architecture', () {
    expect(TaskStatus.inProgress.wireName, 'in_progress');
    expect(TaskStatus.parse('in_review'), TaskStatus.inReview);
  });

  test(
    'TeamBootstrap seeds the Sebat default workspace and general channel',
    () async {
      final firestore = FakeFirebaseFirestore();
      final result = await TeamBootstrap(firestore: firestore).ensureReady();
      expect(result.teamId, TeamBootstrap.defaultTeamId);
      expect(result.workspaceName, TeamBootstrap.defaultWorkspaceName);
      expect(result.generalChannelId, 'default_general');
      expect(result.standupChannelId, 'default_standup');
      expect(result.seeded, isTrue);

      final workspace = await firestore
          .collection('workspaces')
          .doc('default')
          .get();
      expect(workspace.data()?['name'], TeamBootstrap.defaultWorkspaceName);

      final channel = await firestore
          .collection('channels')
          .doc('default_general')
          .get();
      expect(channel.data()?['type'], 'general');
    },
  );

  test('Firebase options expose a projectId for bootstrap', () {
    expect(DefaultFirebaseOptions.android.projectId, isNotEmpty);
    expect(DefaultFirebaseOptions.android.apiKey, isNotEmpty);
  });
}
