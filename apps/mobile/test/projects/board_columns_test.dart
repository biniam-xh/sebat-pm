import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/features/projects/data/project_models.dart';
import 'package:sebatpm/features/projects/data/projects_repository.dart';
import 'package:sebatpm/features/projects/project_board_screen.dart';
import 'package:sebatpm/features/projects/projects_scope.dart';
import '../support/team_seed.dart';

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
    await seedMember(db, uid: 'mia', name: 'Mia');
  });

  Future<Project> seedProject() =>
      repo.createProject(workspaceId: 'default', name: 'Web', actor: mia);

  Future<List<String>?> storedColumns(String projectId) async =>
      ((await db.collection('projects').doc(projectId).get()).data()?['columns']
              as List?)
          ?.cast<String>();

  group('T-025: BoardColumns', () {
    test('parse keeps workflow order and falls back to all', () {
      expect(BoardColumns.parse(null), TaskStatus.values);
      expect(BoardColumns.parse(['done']), TaskStatus.values);
      expect(BoardColumns.parse(['done', 'bogus', 'backlog']), [
        TaskStatus.backlog,
        TaskStatus.done,
      ]);
    });

    test('statusChoices keeps a task status outside the columns', () {
      const p = Project(
        id: 'p',
        workspaceId: 'w',
        name: 'n',
        columns: [TaskStatus.backlog, TaskStatus.done],
      );
      expect(p.statusChoices(), [TaskStatus.backlog, TaskStatus.done]);
      expect(p.statusChoices(TaskStatus.ready), [
        TaskStatus.backlog,
        TaskStatus.ready,
        TaskStatus.done,
      ]);
    });
  });

  group('T-025: setColumns', () {
    test('saves the chosen columns in order', () async {
      final p = await seedProject();
      await repo.setColumns(p.id, [TaskStatus.done, TaskStatus.inProgress]);
      expect(await storedColumns(p.id), ['in_progress', 'done']);
      final reloaded = await repo.watchProject(p.id).first;
      expect(reloaded!.columns, [TaskStatus.inProgress, TaskStatus.done]);
    });

    test('refuses fewer than two, or hiding a column with tasks', () async {
      final p = await seedProject();
      await expectLater(
        repo.setColumns(p.id, [TaskStatus.done]),
        throwsA(isA<ProjectsException>()),
      );
      await repo.createTask(
        p.id,
        const TaskDraft(title: 'Spec', status: TaskStatus.ready),
        actor: mia,
      );
      await expectLater(
        repo.setColumns(p.id, [TaskStatus.backlog, TaskStatus.done]),
        throwsA(
          isA<ProjectsException>().having(
            (e) => e.message,
            'message',
            contains('Ready still has tasks'),
          ),
        ),
      );
      expect(await storedColumns(p.id), isNull);
    });
  });

  testWidgets('T-025: hide columns from the project menu', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final p = await seedProject();
    await repo.createTask(
      p.id,
      const TaskDraft(title: 'Ship it', status: TaskStatus.done),
      actor: mia,
    );
    await tester.pumpWidget(
      ProjectsScope(
        repository: repo,
        workspaceId: 'default',
        actor: () => mia,
        child: MaterialApp(
          home: Scaffold(body: ProjectBoardScreen(projectId: p.id)),
        ),
      ),
    );
    await settle(tester);
    expect(find.byKey(const ValueKey('column-ready')), findsOneWidget);

    await tester.tap(find.byTooltip('Project menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Board columns'));
    await tester.pumpAndSettle();

    // Done holds a task, so it cannot be turned off.
    final done = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('column-toggle-done')),
    );
    expect(done.onChanged, isNull);
    expect(find.textContaining('1 task: move them first'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('column-toggle-ready')));
    await tester.tap(find.byKey(const ValueKey('column-toggle-in_review')));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    await tester.pumpAndSettle();

    expect(await storedColumns(p.id), ['backlog', 'in_progress', 'done']);
    expect(find.byKey(const ValueKey('column-ready')), findsNothing);
    expect(find.byKey(const ValueKey('column-in_review')), findsNothing);
    expect(find.byKey(const ValueKey('column-done')), findsOneWidget);
  });
}
