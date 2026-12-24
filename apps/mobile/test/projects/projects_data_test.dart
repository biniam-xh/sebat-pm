import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/data/integration/board_channel_poster.dart';
import 'package:sebatpm/data/integration/channel_ref.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/data/chat_integration.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';
import 'package:sebatpm/features/projects/data/project_models.dart';
import 'package:sebatpm/features/projects/data/projects_repository.dart';
import 'package:sebatpm/features/projects/data/task_mover.dart';

const mia = ProjectActor(uid: 'mia', displayName: 'Mia');

/// Records board posts instead of writing them.
class RecordingPoster implements BoardChannelPoster {
  final posts =
      <({String channelId, TaskRef task, TaskStatus from, TaskStatus to})>[];
  bool fail = false;

  @override
  Future<void> postStatusChange({
    required String channelId,
    required TaskRef task,
    required TaskStatus fromStatus,
    required TaskStatus toStatus,
    required String actorUid,
    required String actorName,
  }) async {
    if (fail) throw Exception('offline');
    posts.add((
      channelId: channelId,
      task: task,
      from: fromStatus,
      to: toStatus,
    ));
  }
}

void main() {
  late FakeFirebaseFirestore db;
  late FirestoreProjectsRepository repo;

  setUp(() async {
    db = FakeFirebaseFirestore();
    repo = FirestoreProjectsRepository(db);
    await TeamBootstrap(firestore: db).ensureReady();
  });

  Future<Project> project([String name = 'Mobile App']) => repo.createProject(
    workspaceId: 'default',
    name: name,
    description: 'Core app',
    actor: mia,
  );

  group('T-007 projects', () {
    test('create lists the project; archive flags it', () async {
      final p = await project();
      var list = await repo.watchProjects('default').first;
      expect(list.single.name, 'Mobile App');
      expect(list.single.description, 'Core app');
      expect(list.single.archived, isFalse);

      await repo.setArchived(p.id, true);
      list = await repo.watchProjects('default').first;
      expect(list.single.archived, isTrue);
    });

    test('name is required and trimmed', () async {
      expect(
        () =>
            repo.createProject(workspaceId: 'default', name: '   ', actor: mia),
        throwsA(isA<ProjectsException>()),
      );
      final p = await project('  Spaced  ');
      expect(p.name, 'Spaced');
    });

    test('projects are scoped to their workspace', () async {
      await project();
      await repo.createProject(workspaceId: 'other', name: 'X', actor: mia);
      final list = await repo.watchProjects('default').first;
      expect(list.map((p) => p.name), ['Mobile App']);
    });

    test('edit updates name and description', () async {
      final p = await project();
      await repo.updateProject(p.id, name: 'App v2', description: 'Next');
      final updated = await repo.watchProject(p.id).first;
      expect(updated!.name, 'App v2');
      expect(updated.description, 'Next');
    });
  });

  group('T-008 epics / T-009 tags', () {
    test('epics are created and edited', () async {
      final p = await project();
      final e = await repo.createEpic(
        p.id,
        title: 'Onboarding',
        color: LabelColors.values.first,
      );
      await repo.updateEpic(
        p.id,
        e.id,
        title: 'Onboarding flow',
        description: 'First run',
        color: null,
      );
      final epics = await repo.watchEpics(p.id).first;
      expect(epics.single.title, 'Onboarding flow');
      expect(epics.single.description, 'First run');
      expect(epics.single.color, isNull);
    });

    test('tag names are unique per project, case-insensitively', () async {
      final p = await project();
      await repo.createTag(p.id, name: 'Backend', color: 1);
      expect(
        () => repo.createTag(p.id, name: 'backend', color: 2),
        throwsA(isA<ProjectsException>()),
      );
      // Another project may reuse the name.
      final other = await project('Website');
      await repo.createTag(other.id, name: 'Backend', color: 2);
    });
  });

  group('T-010 tasks', () {
    test('new task defaults to backlog; fields persist', () async {
      final p = await project();
      final epic = await repo.createEpic(p.id, title: 'Auth');
      final tag = await repo.createTag(p.id, name: 'UI', color: 1);

      final t = await repo.createTask(
        p.id,
        const TaskDraft(title: 'Login'),
        actor: mia,
      );
      var tasks = await repo.watchTasks(p.id).first;
      expect(tasks.single.status, TaskStatus.backlog);
      expect(tasks.single.createdBy, 'mia');

      await repo.updateTask(
        p.id,
        t.id,
        TaskDraft(
          title: 'Login with email',
          descriptionMd: 'Use **Google** first',
          epicId: epic.id,
          assigneeIds: const ['mia', 'bob'],
          tagIds: [tag.id],
        ),
      );
      final saved = await repo.watchTask(p.id, t.id).first;
      expect(saved!.title, 'Login with email');
      expect(saved.descriptionMd, 'Use **Google** first');
      expect(saved.epicId, epic.id);
      expect(saved.assigneeIds, ['mia', 'bob']);
      expect(saved.tagIds, [tag.id]);

      await repo.setTaskStatus(p.id, t.id, TaskStatus.inReview);
      tasks = await repo.watchTasks(p.id).first;
      expect(tasks.single.status, TaskStatus.inReview);
    });

    test('title is required', () async {
      final p = await project();
      expect(
        () => repo.createTask(p.id, const TaskDraft(title: ' '), actor: mia),
        throwsA(isA<ProjectsException>()),
      );
    });
  });

  group('T-012 filters', () {
    const tasks = [
      Task(
        id: '1',
        projectId: 'p',
        title: 'a',
        assigneeIds: ['mia'],
        tagIds: ['ui'],
      ),
      Task(
        id: '2',
        projectId: 'p',
        title: 'b',
        assigneeIds: ['bob'],
        tagIds: ['api'],
      ),
      Task(id: '3', projectId: 'p', title: 'c', assigneeIds: ['mia', 'bob']),
      Task(id: '4', projectId: 'p', title: 'd'),
    ];
    List<String> ids(TaskFilter f) =>
        f.apply(tasks, myUid: 'mia').map((t) => t.id).toList();

    test('by assignee', () {
      expect(ids(const TaskFilter(assigneeIds: {'bob'})), ['2', '3']);
    });
    test('by tag', () {
      expect(ids(const TaskFilter(tagIds: {'ui'})), ['1']);
    });
    test('assigned to me', () {
      expect(ids(const TaskFilter(assignedToMe: true)), ['1', '3']);
    });
    test('groups combine with AND', () {
      expect(ids(const TaskFilter(assignedToMe: true, tagIds: {'ui'})), ['1']);
    });
    test('cleared shows everything', () {
      expect(ids(const TaskFilter()), ['1', '2', '3', '4']);
    });
  });

  group('T-020 board posts', () {
    test('a move in a linked project posts to the channel', () async {
      final p = await project();
      final t = await repo.createTask(
        p.id,
        const TaskDraft(title: 'Login'),
        actor: mia,
      );
      final poster = RecordingPoster();
      final linked = Project(
        id: p.id,
        workspaceId: 'default',
        name: p.name,
        channelId: 'default_general',
        channelName: 'general',
      );
      await TaskMover(
        repository: repo,
        poster: poster,
      ).move(project: linked, task: t, to: TaskStatus.inProgress, actor: mia);

      expect(poster.posts.single.channelId, 'default_general');
      expect(poster.posts.single.from, TaskStatus.backlog);
      expect(poster.posts.single.to, TaskStatus.inProgress);
      expect(poster.posts.single.task.status, TaskStatus.inProgress);
      final saved = await repo.watchTask(p.id, t.id).first;
      expect(saved!.status, TaskStatus.inProgress);
    });

    test('no link, or posting off: nothing is posted', () async {
      final p = await project();
      final t = await repo.createTask(
        p.id,
        const TaskDraft(title: 'Login'),
        actor: mia,
      );
      final poster = RecordingPoster();
      final mover = TaskMover(repository: repo, poster: poster);

      await mover.move(project: p, task: t, to: TaskStatus.ready, actor: mia);
      final quiet = Project(
        id: p.id,
        workspaceId: 'default',
        name: p.name,
        channelId: 'default_general',
        postBoardEvents: false,
      );
      await mover.move(
        project: quiet,
        task: t.copyWith(status: TaskStatus.ready),
        to: TaskStatus.done,
        actor: mia,
      );
      expect(poster.posts, isEmpty);
    });

    test('a failed post keeps the move and explains', () async {
      final p = await project();
      final t = await repo.createTask(
        p.id,
        const TaskDraft(title: 'Login'),
        actor: mia,
      );
      final poster = RecordingPoster()..fail = true;
      final linked = Project(
        id: p.id,
        workspaceId: 'default',
        name: p.name,
        channelId: 'default_general',
        channelName: 'general',
      );
      await expectLater(
        TaskMover(
          repository: repo,
          poster: poster,
        ).move(project: linked, task: t, to: TaskStatus.done, actor: mia),
        throwsA(
          isA<ProjectsException>().having(
            (e) => e.message,
            'message',
            contains('#general'),
          ),
        ),
      );
      expect((await repo.watchTask(p.id, t.id).first)!.status, TaskStatus.done);
    });

    test('Firestore poster writes a board message with a task ref', () async {
      await FirestoreBoardChannelPoster(db).postStatusChange(
        channelId: 'default_general',
        task: const TaskRef(
          projectId: 'p1',
          taskId: 't1',
          title: 'Fix *login*',
          status: TaskStatus.inProgress,
        ),
        fromStatus: TaskStatus.ready,
        toStatus: TaskStatus.inProgress,
        actorUid: 'mia',
        actorName: 'Mia',
      );
      final msgs = await FirestoreChatRepository(
        db,
      ).watchMessages('default_general').first;
      final m = msgs.single;
      expect(m.authorId, 'mia');
      expect(
        m.bodyMd,
        r'Mia moved **Fix \*login\*** from Ready to In progress.',
      );
      expect(m.taskRef!.taskId, 't1');
      expect(m.taskRef!.projectId, 'p1');
      expect(m.boardEvent!.fromStatus, TaskStatus.ready);
      expect(m.boardEvent!.toStatus, TaskStatus.inProgress);
    });
  });

  group('T-021 project ↔ channel link', () {
    late FirestoreChannelDirectory directory;
    late ChatRepository chat;

    setUp(() {
      chat = FirestoreChatRepository(db);
      directory = FirestoreChannelDirectory(db, chat);
    });

    // The fake Firestore applies transaction writes to its live streams a
    // turn after runTransaction returns; real Firestore does not.
    Future<Project?> fresh(String id) async {
      await pumpEventQueue();
      return repo.watchProject(id).first;
    }

    Future<Channel> channelNamed(String id) async {
      await pumpEventQueue();
      return (await chat.watchChannels('default').first).firstWhere(
        (c) => c.id == id,
      );
    }

    test('link sets both sides; unlink clears both', () async {
      final p = await project();
      await directory.link(
        projectId: p.id,
        projectName: p.name,
        channel: const ChannelRef(
          channelId: 'default_general',
          name: 'general',
        ),
      );
      var saved = await fresh(p.id);
      expect(saved!.channelId, 'default_general');
      expect(saved.channelName, 'general');
      var channel = await channelNamed('default_general');
      expect(channel.projectId, p.id);
      expect(channel.projectName, 'Mobile App');

      await directory.unlink(projectId: p.id);
      saved = await fresh(p.id);
      expect(saved!.channelId, isNull);
      channel = await channelNamed('default_general');
      expect(channel.projectId, isNull);
    });

    test('relinking clears the stale side on both ends', () async {
      final author = const ChatAuthor(uid: 'mia', displayName: 'Mia');
      await chat.createChannel(
        workspaceId: 'default',
        rawName: 'design',
        author: author,
      );
      final a = await project('A');
      final b = await project('B');
      const general = ChannelRef(channelId: 'default_general', name: 'general');
      const design = ChannelRef(channelId: 'default_design', name: 'design');

      await directory.link(projectId: a.id, projectName: 'A', channel: general);
      // A moves to #design: #general must no longer point at A.
      await directory.link(projectId: a.id, projectName: 'A', channel: design);
      expect((await channelNamed('default_general')).projectId, isNull);
      expect((await channelNamed('default_design')).projectId, a.id);

      // B takes #design: A must no longer point at #design.
      await directory.link(projectId: b.id, projectName: 'B', channel: design);
      expect((await fresh(a.id))!.channelId, isNull);
      expect((await channelNamed('default_design')).projectId, b.id);
    });

    test('renaming a linked project updates the channel copy', () async {
      final p = await project();
      await directory.link(
        projectId: p.id,
        projectName: p.name,
        channel: const ChannelRef(
          channelId: 'default_general',
          name: 'general',
        ),
      );
      await repo.updateProject(p.id, name: 'Renamed', description: '');
      expect((await channelNamed('default_general')).projectName, 'Renamed');
    });
  });
}
