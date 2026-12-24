import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/features/projects/data/project_models.dart';
import 'package:sebatpm/features/projects/data/projects_repository.dart';
import 'package:sebatpm/features/projects/project_board_screen.dart';
import 'package:sebatpm/features/projects/projects_home_screen.dart';
import 'package:sebatpm/features/projects/projects_scope.dart';

const mia = ProjectActor(uid: 'mia', displayName: 'Mia');

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late FakeFirebaseFirestore db;
  late FirestoreProjectsRepository repo;

  setUp(() async {
    db = FakeFirebaseFirestore();
    repo = FirestoreProjectsRepository(db);
    await db.collection('users').doc('mia').set({'displayName': 'Mia'});
    await db.collection('users').doc('bob').set({'displayName': 'Bob'});
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProjectsScope(
        repository: repo,
        workspaceId: 'default',
        actor: () => mia,
        child: MaterialApp(home: Scaffold(body: home)),
      ),
    );
    await settle(tester);
  }

  Future<Project> seedProject([String name = 'Mobile App']) =>
      repo.createProject(workspaceId: 'default', name: name, actor: mia);

  // Read stored data with get(): live streams wait on timers that a widget
  // test's fake clock does not advance outside pump().
  Future<String?> storedStatus(String projectId, String taskId) async =>
      (await db
                  .collection('projects')
                  .doc(projectId)
                  .collection('tasks')
                  .doc(taskId)
                  .get())
              .data()?['status']
          as String?;

  Finder inColumn(TaskStatus s, Finder f) => find.descendant(
    of: find.byKey(ValueKey('column-${s.wireName}')),
    matching: f,
  );

  testWidgets('T-007: create a project from the list; it opens and is listed', (
    tester,
  ) async {
    await pump(tester, const ProjectsHomeScreen());
    expect(find.text('No projects yet.'), findsOneWidget);

    await tester.tap(find.text('New project'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('project-name')),
      'Mobile App',
    );
    await tester.enterText(
      find.byKey(const ValueKey('project-description')),
      'Core app',
    );
    await tester.tap(find.text('Create'));
    await settle(tester);
    await tester.pumpAndSettle();

    // The new project's board is open.
    expect(find.widgetWithText(AppBar, 'Mobile App'), findsOneWidget);
    expect(find.text('BACKLOG'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Mobile App'), findsOneWidget);
    expect(find.text('Core app'), findsOneWidget);
  });

  testWidgets('T-007: archived projects leave the default list', (
    tester,
  ) async {
    await seedProject('Old');
    await seedProject('Current');
    await pump(tester, const ProjectsHomeScreen());

    await tester.tap(find.text('Old'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Project menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive project'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Archive'));
    await settle(tester);
    await tester.pumpAndSettle();

    expect(find.text('Old'), findsNothing);
    expect(find.text('Current'), findsOneWidget);
    await tester.tap(find.text('Show archived (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Old'), findsOneWidget);
    expect(find.text('Archived'), findsOneWidget);
  });

  testWidgets('T-011: tasks sit in their status column; drag moves them', (
    tester,
  ) async {
    final p = await seedProject();
    final a = await repo.createTask(
      p.id,
      const TaskDraft(title: 'Alpha'),
      actor: mia,
    );
    await repo.createTask(
      p.id,
      const TaskDraft(title: 'Beta', status: TaskStatus.done),
      actor: mia,
    );
    await pump(tester, ProjectBoardScreen(projectId: p.id));

    expect(inColumn(TaskStatus.backlog, find.text('Alpha')), findsOneWidget);
    expect(inColumn(TaskStatus.done, find.text('Beta')), findsOneWidget);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(ValueKey('task-${a.id}'))),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('column-ready'))),
    );
    await tester.pump();
    await gesture.up();
    await settle(tester);

    expect(inColumn(TaskStatus.ready, find.text('Alpha')), findsOneWidget);
    expect(inColumn(TaskStatus.backlog, find.text('Alpha')), findsNothing);
    expect(
      await storedStatus(p.id, a.id),
      'ready',
      reason: 'persisted for others',
    );
  });

  testWidgets('T-010: add a task with assignee and tag from the board', (
    tester,
  ) async {
    final p = await seedProject();
    await repo.createTag(p.id, name: 'UI', color: LabelColors.values.first);
    await pump(tester, ProjectBoardScreen(projectId: p.id));

    await tester.tap(find.byKey(const ValueKey('add-backlog')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('task-title')), 'Login');
    await tester.tap(find.widgetWithText(FilterChip, 'Bob'));
    await tester.tap(find.widgetWithText(FilterChip, 'UI'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle(tester);
    await tester.pumpAndSettle();

    expect(inColumn(TaskStatus.backlog, find.text('Login')), findsOneWidget);
    final docs =
        (await db.collection('projects').doc(p.id).collection('tasks').get())
            .docs;
    final task = docs.single.data();
    expect(task['status'], 'backlog');
    expect(task['assigneeIds'], ['bob']);
    expect(task['tagIds'], hasLength(1));
  });

  testWidgets('board "Add task" stays above the system gesture bar', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(bottom: 60);
    addTearDown(tester.view.reset);
    final p = await seedProject();
    await pump(tester, ProjectBoardScreen(projectId: p.id));

    final screenBottom =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final buttonBottom = tester
        .getBottomLeft(find.byKey(const ValueKey('add-backlog')))
        .dy;
    expect(
      buttonBottom,
      lessThanOrEqualTo(screenBottom - 60 / tester.view.devicePixelRatio),
    );
  });

  testWidgets('T-010: task detail shows fields and can move status', (
    tester,
  ) async {
    final p = await seedProject();
    final epic = await repo.createEpic(p.id, title: 'Auth');
    final tag = await repo.createTag(p.id, name: 'Backend', color: 1);
    final t = await repo.createTask(
      p.id,
      TaskDraft(
        title: 'Fix login timeout',
        descriptionMd: 'Happens after **30s**',
        epicId: epic.id,
        assigneeIds: const ['bob'],
        tagIds: [tag.id],
      ),
      actor: mia,
    );
    await pump(tester, ProjectBoardScreen(projectId: p.id));

    await tester.tap(find.text('Fix login timeout'));
    await tester.pumpAndSettle();
    expect(find.text('Auth'), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('Backend'), findsOneWidget);
    expect(find.text('Backlog'), findsOneWidget);
    expect(find.textContaining('30s', findRichText: true), findsOneWidget);
    expect(find.text('Created by Mia'), findsOneWidget);

    await tester.tap(find.text('Move to'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In review'));
    await settle(tester);

    expect(await storedStatus(p.id, t.id), 'in_review');
    expect(find.text('In review'), findsOneWidget);
  });

  testWidgets('T-012: assigned-to-me and tag filters, then clear', (
    tester,
  ) async {
    final p = await seedProject();
    final ui = await repo.createTag(p.id, name: 'UI', color: 1);
    await repo.createTask(
      p.id,
      const TaskDraft(title: 'Mine', assigneeIds: ['mia']),
      actor: mia,
    );
    await repo.createTask(
      p.id,
      TaskDraft(title: 'Bobs', assigneeIds: const ['bob'], tagIds: [ui.id]),
      actor: mia,
    );
    await pump(tester, ProjectBoardScreen(projectId: p.id));
    expect(find.text('Mine'), findsOneWidget);
    expect(find.text('Bobs'), findsOneWidget);

    await tester.tap(find.text('Assigned to me'));
    await tester.pump();
    expect(find.text('Mine'), findsOneWidget);
    expect(find.text('Bobs'), findsNothing);

    await tester.tap(find.text('Clear'));
    await tester.pump();
    await tester.tap(find.text('Tags'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'UI').first);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Mine'), findsNothing);
    expect(find.text('Bobs'), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget);

    await tester.tap(find.text('Clear'));
    await tester.pump();
    expect(find.text('Mine'), findsOneWidget);
    expect(find.text('Bobs'), findsOneWidget);
  });

  testWidgets('T-008/T-009: create an epic and a tag', (tester) async {
    final p = await seedProject();
    await pump(tester, ProjectBoardScreen(projectId: p.id));

    await tester.tap(find.byTooltip('Project menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Epics & tags'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('New epic'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('epic-title')),
      'Payments',
    );
    await tester.tap(find.text('Create'));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(find.text('Payments'), findsOneWidget);

    await tester.tap(find.text('Tags'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New tag'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('tag-name')), 'Backend');
    await tester.tap(find.text('Create'));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(find.text('Backend'), findsOneWidget);

    final project = db.collection('projects').doc(p.id);
    expect(
      (await project.collection('epics').get()).docs.single['title'],
      'Payments',
    );
    expect(
      (await project.collection('tags').get()).docs.single['name'],
      'Backend',
    );
  });

  test('Projects does not import Chat (feature boundary)', () {
    final imports = RegExp(
      r'''^import\s+['"][^'"]*features/chat''',
      multiLine: true,
    );
    final dir = Directory('lib/features/projects');
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      expect(
        imports.hasMatch(f.readAsStringSync()),
        isFalse,
        reason: '${f.path} imports Chat',
      );
    }
  });
}
