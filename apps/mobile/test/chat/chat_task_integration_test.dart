import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/data/integration/channel_ref.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/chat_home_screen.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/chat_integration.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';

const me = ChatAuthor(uid: 'me', displayName: 'Mia');
const task = TaskRef(
  projectId: 'p1',
  taskId: 't1',
  title: 'Fix login timeout',
  status: TaskStatus.inProgress,
);

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late FakeFirebaseFirestore db;
  late FirestoreChatRepository repo;
  final openedTasks = <TaskRef>[];
  final openedProjects = <String>[];

  setUp(() async {
    db = FakeFirebaseFirestore();
    repo = FirestoreChatRepository(db);
    openedTasks.clear();
    openedProjects.clear();
    await TeamBootstrap(firestore: db).ensureReady();
  });

  Future<void> pumpChat(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatScope(
            repository: repo,
            workspaceId: TeamBootstrap.defaultTeamId,
            onOpenTask: openedTasks.add,
            onOpenProject: openedProjects.add,
            child: const ChatHomeScreen(author: me),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('T-019/T-020: board post shows an app card that opens the task', (
    tester,
  ) async {
    await pumpChat(tester);
    await FirestoreBoardChannelPoster(db).postStatusChange(
      channelId: 'default_general',
      task: task,
      fromStatus: TaskStatus.ready,
      toStatus: TaskStatus.inProgress,
      actorUid: 'alex',
      actorName: 'Alex Lee',
    );
    await settle(tester);

    expect(find.text('SebatPM'), findsOneWidget);
    expect(find.text('APP'), findsOneWidget);
    expect(find.text('Task status updated by Alex Lee'), findsOneWidget);
    expect(find.text('Fix login timeout'), findsOneWidget);
    expect(find.text('In progress'), findsOneWidget);
    expect(find.textContaining('Updated by Alex Lee'), findsOneWidget);

    await tester.tap(find.text('Open task'));
    await tester.pump();
    expect(openedTasks.single.taskId, 't1');
    expect(openedTasks.single.projectId, 'p1');
  });

  testWidgets('T-021: a linked channel shows its project; tap opens it', (
    tester,
  ) async {
    await db.collection('projects').doc('p1').set({
      'workspaceId': 'default',
      'name': 'Mobile App',
      'description': '',
      'archived': false,
    });
    await FirestoreChannelDirectory(db, repo).link(
      projectId: 'p1',
      projectName: 'Mobile App',
      channel: const ChannelRef(channelId: 'default_general', name: 'general'),
    );
    await pumpChat(tester);

    await tester.tap(find.byTooltip('Open linked project'));
    await tester.pump();
    expect(openedProjects, ['p1']);
  });
}
