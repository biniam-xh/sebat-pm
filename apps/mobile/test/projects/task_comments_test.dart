import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/data/content/attachment_storage.dart';
import 'package:sebatpm/data/content/rich_content.dart';
import 'package:sebatpm/features/projects/data/project_models.dart';
import 'package:sebatpm/features/projects/data/projects_repository.dart';
import 'package:sebatpm/features/projects/projects_scope.dart';
import 'package:sebatpm/features/projects/task_detail_screen.dart';

const mia = ProjectActor(uid: 'mia', displayName: 'Mia');

class FakeAttachmentStorage implements AttachmentStorage {
  final uploads = <String, String>{}; // path -> contentType

  @override
  Future<String> upload({
    required String path,
    required Uint8List bytes,
    required String contentType,
  }) async {
    uploads[path] = contentType;
    return 'https://files.example/$path';
  }
}

PendingAttachment file(String name, String mime, int size) => PendingAttachment(
  name: name,
  mimeType: mime,
  sizeBytes: size,
  readBytes: () async => Uint8List(size),
);

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late FakeFirebaseFirestore db;
  late FakeAttachmentStorage storage;
  late FirestoreProjectsRepository repo;
  late Project project;
  late Task task;

  setUp(() async {
    db = FakeFirebaseFirestore();
    storage = FakeAttachmentStorage();
    repo = FirestoreProjectsRepository(db, storage: storage);
    await db.collection('users').doc('mia').set({'displayName': 'Mia'});
    await db.collection('users').doc('bob').set({'displayName': 'Bob Stone'});
    project = await repo.createProject(
      workspaceId: 'default',
      name: 'Mobile App',
      actor: mia,
    );
    task = await repo.createTask(
      project.id,
      const TaskDraft(title: 'Fix login'),
      actor: mia,
    );
  });

  group('T-013 comment data', () {
    test('comment with mention and attachment is stored together', () async {
      await repo.addComment(
        project.id,
        task.id,
        bodyMd: 'See [@Bob Stone](mention:bob) **now**',
        author: mia,
        attachments: [file('log.txt', 'text/plain', 20)],
        mentionIds: const ['bob'],
      );
      final comments = await repo.watchComments(project.id, task.id).first;
      final c = comments.single;
      expect(c.authorId, 'mia');
      expect(c.authorName, 'Mia');
      expect(c.mentionIds, ['bob']);
      expect(c.attachments.single.name, 'log.txt');
      final path = storage.uploads.keys.single;
      expect(
        path,
        startsWith('projects/${project.id}/tasks/${task.id}/${c.id}/'),
      );
      final meta = await db
          .collection('attachments')
          .doc(c.attachments.single.id)
          .get();
      expect(meta['uploadedBy'], 'mia');
      expect(meta['taskId'], task.id);
    });

    test('empty, oversized, or disallowed comments are rejected', () async {
      Future<void> add({
        String body = '',
        List<PendingAttachment> files = const [],
      }) => repo.addComment(
        project.id,
        task.id,
        bodyMd: body,
        author: mia,
        attachments: files,
      );

      await expectLater(add(body: '  '), throwsA(isA<ProjectsException>()));
      await expectLater(
        add(body: 'x' * 4001),
        throwsA(isA<ProjectsException>()),
      );
      await expectLater(
        add(files: [file('big.pdf', 'application/pdf', 11 * 1024 * 1024)]),
        throwsA(isA<ProjectsException>()),
      );
      await expectLater(
        add(files: [file('run.exe', 'application/x-msdownload', 10)]),
        throwsA(isA<ProjectsException>()),
      );
      expect(storage.uploads, isEmpty);
      expect(await repo.watchComments(project.id, task.id).first, isEmpty);
    });

    test('attachments alone are a valid comment', () async {
      await repo.addComment(
        project.id,
        task.id,
        bodyMd: '',
        author: mia,
        attachments: [file('shot.png', 'image/png', 10)],
      );
      final c = (await repo.watchComments(project.id, task.id).first).single;
      expect(c.bodyMd, isEmpty);
      expect(c.attachments.single.isImage, isTrue);
    });
  });

  testWidgets('T-013: comment with a mention and attachment from task detail', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProjectsScope(
        repository: repo,
        workspaceId: 'default',
        actor: () => mia,
        pickAttachments: () async => [file('spec.pdf', 'application/pdf', 30)],
        child: MaterialApp(
          home: TaskDetailScreen(projectId: project.id, taskId: task.id),
        ),
      ),
    );
    await settle(tester);
    expect(
      find.text('No comments yet. Type @ to mention someone.'),
      findsOneWidget,
    );

    final field = find.widgetWithText(TextField, 'Add a comment');
    await tester.enterText(field, 'Ping @Bo');
    await tester.pump();
    await tester.tap(find.widgetWithText(ListTile, 'Bob Stone'));
    await tester.pump();
    await tester.enterText(
      find.byType(TextField).last,
      '${tester.widget<TextField>(find.byType(TextField).last).controller!.text}please review',
    );
    await tester.tap(find.byTooltip('Attach'));
    await tester.pump();
    expect(find.textContaining('spec.pdf'), findsOneWidget);

    await tester.tap(find.byTooltip('Send'));
    await settle(tester);

    final c = (await repo.watchComments(project.id, task.id).first).single;
    expect(c.bodyMd, 'Ping [@Bob Stone](mention:bob) please review');
    expect(c.mentionIds, ['bob']);
    expect(c.attachments.single.name, 'spec.pdf');
    expect(
      find.textContaining('@Bob Stone', findRichText: true),
      findsOneWidget,
    );
    expect(find.byTooltip('Open spec.pdf'), findsOneWidget);
  });
}
