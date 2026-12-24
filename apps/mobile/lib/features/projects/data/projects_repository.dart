import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:sebatpm/data/content/attachment_storage.dart';
import 'package:sebatpm/data/content/rich_content.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/features/projects/data/project_models.dart';

/// Projects, epics, tags and tasks (T-007 – T-012).
abstract class ProjectsRepository {
  /// All projects in the workspace, archived included (the UI filters).
  Stream<List<Project>> watchProjects(String workspaceId);
  Stream<Project?> watchProject(String projectId);
  Future<Project> createProject({
    required String workspaceId,
    required String name,
    String description = '',
    required ProjectActor actor,
  });
  Future<void> updateProject(
    String projectId, {
    required String name,
    required String description,
  });
  Future<void> setArchived(String projectId, bool archived);

  /// Whether board moves are posted to the linked channel (T-020).
  Future<void> setPostBoardEvents(String projectId, bool enabled);

  /// Sets the board's columns (T-025). Throws [ProjectsException] for fewer
  /// than [BoardColumns.minCount], or when a removed column still has tasks.
  Future<void> setColumns(String projectId, List<TaskStatus> columns);

  Stream<List<Epic>> watchEpics(String projectId);
  Future<Epic> createEpic(
    String projectId, {
    required String title,
    String description = '',
    int? color,
  });
  Future<void> updateEpic(
    String projectId,
    String epicId, {
    required String title,
    required String description,
    int? color,
  });

  Stream<List<Tag>> watchTags(String projectId);
  Future<Tag> createTag(
    String projectId, {
    required String name,
    required int color,
  });
  Future<void> updateTag(
    String projectId,
    String tagId, {
    required String name,
    required int color,
  });

  /// Active (non-archived) tasks, oldest first.
  Stream<List<Task>> watchTasks(String projectId);
  Stream<Task?> watchTask(String projectId, String taskId);
  Future<Task> createTask(
    String projectId,
    TaskDraft draft, {
    required ProjectActor actor,
  });
  Future<void> updateTask(String projectId, String taskId, TaskDraft draft);
  Future<void> setTaskStatus(
    String projectId,
    String taskId,
    TaskStatus status,
  );

  Stream<List<Member>> watchMembers();

  /// Whether comments can carry attachments (Storage is configured).
  bool get supportsAttachments;

  /// Comments on a task, oldest first (T-013).
  Stream<List<TaskComment>> watchComments(String projectId, String taskId);

  /// Uploads [attachments], then writes the comment and attachment metadata
  /// together. Throws [ProjectsException] with a user-facing message.
  Future<void> addComment(
    String projectId,
    String taskId, {
    required String bodyMd,
    required ProjectActor author,
    List<PendingAttachment> attachments = const [],
    List<String> mentionIds = const [],
  });
}

class FirestoreProjectsRepository implements ProjectsRepository {
  FirestoreProjectsRepository(this._db, {this._storage});

  final FirebaseFirestore _db;
  final AttachmentStorage? _storage;

  CollectionReference<Map<String, dynamic>> get _projects =>
      _db.collection('projects');
  CollectionReference<Map<String, dynamic>> _sub(
    String projectId,
    String name,
  ) => _projects.doc(projectId).collection(name);

  // ---- Projects ---------------------------------------------------------

  @override
  Stream<List<Project>> watchProjects(String workspaceId) {
    return _projects
        .where('workspaceId', isEqualTo: workspaceId)
        .snapshots()
        .map((snap) {
          final list = [for (final d in snap.docs) _project(d.id, d.data())];
          // Client sort avoids a composite index; the list is small.
          list.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
          return list;
        });
  }

  @override
  Stream<Project?> watchProject(String projectId) => _projects
      .doc(projectId)
      .snapshots()
      .map((d) => d.exists ? _project(d.id, d.data()!) : null);

  @override
  Future<Project> createProject({
    required String workspaceId,
    required String name,
    String description = '',
    required ProjectActor actor,
  }) async {
    final cleanName = _required(
      name,
      'Project name',
      ProjectLimits.projectName,
    );
    final cleanDesc = _optional(
      description,
      'Description',
      ProjectLimits.projectDescription,
    );
    final ref = _projects.doc();
    await ref.set({
      'workspaceId': workspaceId,
      'name': cleanName,
      'description': cleanDesc,
      'archived': false,
      'postBoardEvents': true,
      'createdBy': actor.uid,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return Project(
      id: ref.id,
      workspaceId: workspaceId,
      name: cleanName,
      description: cleanDesc,
      createdBy: actor.uid,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<void> updateProject(
    String projectId, {
    required String name,
    required String description,
  }) async {
    final cleanName = _required(
      name,
      'Project name',
      ProjectLimits.projectName,
    );
    final cleanDesc = _optional(
      description,
      'Description',
      ProjectLimits.projectDescription,
    );
    final ref = _projects.doc(projectId);
    final channelId = (await ref.get()).data()?['channelId'] as String?;
    final batch = _db.batch()
      ..update(ref, {
        'name': cleanName,
        'description': cleanDesc,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    // Keep the linked channel's denormalized name current (T-021).
    if (channelId != null) {
      batch.update(_db.collection('channels').doc(channelId), {
        'projectName': cleanName,
      });
    }
    await batch.commit();
  }

  @override
  Future<void> setArchived(String projectId, bool archived) =>
      _projects.doc(projectId).update({
        'archived': archived,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> setPostBoardEvents(String projectId, bool enabled) =>
      _projects.doc(projectId).update({
        'postBoardEvents': enabled,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> setColumns(String projectId, List<TaskStatus> columns) async {
    final keep = {...columns};
    if (keep.length < BoardColumns.minCount) {
      throw const ProjectsException(
        'Keep at least ${BoardColumns.minCount} columns.',
      );
    }
    for (final s in TaskStatus.values.where((s) => !keep.contains(s))) {
      final inUse = await _projects
          .doc(projectId)
          .collection('tasks')
          .where('status', isEqualTo: s.wireName)
          .where('archived', isEqualTo: false)
          .limit(1)
          .get();
      if (inUse.docs.isNotEmpty) {
        throw ProjectsException(
          '${s.label} still has tasks. Move them to another column first.',
        );
      }
    }
    await _projects.doc(projectId).update({
      'columns': [
        for (final s in TaskStatus.values)
          if (keep.contains(s)) s.wireName,
      ],
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // ---- Epics ------------------------------------------------------------

  @override
  Stream<List<Epic>> watchEpics(String projectId) =>
      _sub(projectId, 'epics').snapshots().map((snap) {
        final list = [
          for (final d in snap.docs)
            Epic(
              id: d.id,
              title: d.data()['title'] as String? ?? '',
              description: d.data()['description'] as String? ?? '',
              color: d.data()['color'] as int?,
              createdAt: _time(d.data()['createdAt']),
            ),
        ];
        list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
        return list;
      });

  @override
  Future<Epic> createEpic(
    String projectId, {
    required String title,
    String description = '',
    int? color,
  }) async {
    final cleanTitle = _required(title, 'Epic title', ProjectLimits.epicTitle);
    final cleanDesc = _optional(
      description,
      'Description',
      ProjectLimits.projectDescription,
    );
    final ref = _sub(projectId, 'epics').doc();
    await ref.set({
      'title': cleanTitle,
      'description': cleanDesc,
      'color': color,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return Epic(
      id: ref.id,
      title: cleanTitle,
      description: cleanDesc,
      color: color,
    );
  }

  @override
  Future<void> updateEpic(
    String projectId,
    String epicId, {
    required String title,
    required String description,
    int? color,
  }) async {
    final cleanTitle = _required(title, 'Epic title', ProjectLimits.epicTitle);
    final cleanDesc = _optional(
      description,
      'Description',
      ProjectLimits.projectDescription,
    );
    await _sub(projectId, 'epics').doc(epicId).update({
      'title': cleanTitle,
      'description': cleanDesc,
      'color': color,
    });
  }

  // ---- Tags -------------------------------------------------------------

  @override
  Stream<List<Tag>> watchTags(String projectId) =>
      _sub(projectId, 'tags').snapshots().map((snap) {
        final list = [
          for (final d in snap.docs)
            Tag(
              id: d.id,
              name: d.data()['name'] as String? ?? '',
              color: d.data()['color'] as int? ?? LabelColors.values.last,
            ),
        ];
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        return list;
      });

  @override
  Future<Tag> createTag(
    String projectId, {
    required String name,
    required int color,
  }) async {
    final clean = _required(name, 'Tag name', ProjectLimits.tagName);
    await _ensureTagNameFree(projectId, clean);
    final ref = _sub(projectId, 'tags').doc();
    await ref.set({'name': clean, 'color': color});
    return Tag(id: ref.id, name: clean, color: color);
  }

  @override
  Future<void> updateTag(
    String projectId,
    String tagId, {
    required String name,
    required int color,
  }) async {
    final clean = _required(name, 'Tag name', ProjectLimits.tagName);
    await _ensureTagNameFree(projectId, clean, except: tagId);
    await _sub(
      projectId,
      'tags',
    ).doc(tagId).update({'name': clean, 'color': color});
  }

  Future<void> _ensureTagNameFree(
    String projectId,
    String name, {
    String? except,
  }) async {
    final existing = await _sub(projectId, 'tags').get();
    final taken = existing.docs.any(
      (d) =>
          d.id != except &&
          (d.data()['name'] as String? ?? '').toLowerCase() ==
              name.toLowerCase(),
    );
    if (taken) throw ProjectsException('Tag "$name" already exists.');
  }

  // ---- Tasks ------------------------------------------------------------

  @override
  Stream<List<Task>> watchTasks(String projectId) =>
      _sub(projectId, 'tasks').snapshots().map((snap) {
        final list = [
          for (final d in snap.docs) _task(projectId, d.id, d.data()),
        ].where((t) => !t.archived).toList();
        list.sort(
          (a, b) => (a.createdAt ?? DateTime(9999)).compareTo(
            b.createdAt ?? DateTime(9999),
          ),
        );
        return list;
      });

  @override
  Stream<Task?> watchTask(String projectId, String taskId) =>
      _sub(projectId, 'tasks')
          .doc(taskId)
          .snapshots()
          .map((d) => d.exists ? _task(projectId, d.id, d.data()!) : null);

  @override
  Future<Task> createTask(
    String projectId,
    TaskDraft draft, {
    required ProjectActor actor,
  }) async {
    final data = _taskFields(draft);
    final ref = _sub(projectId, 'tasks').doc();
    await ref.set({
      ...data,
      'createdBy': actor.uid,
      'archived': false,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return _task(projectId, ref.id, {...data, 'createdBy': actor.uid});
  }

  @override
  Future<void> updateTask(
    String projectId,
    String taskId,
    TaskDraft draft,
  ) async {
    await _sub(projectId, 'tasks').doc(taskId).update({
      ..._taskFields(draft),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> setTaskStatus(
    String projectId,
    String taskId,
    TaskStatus status,
  ) => _sub(projectId, 'tasks').doc(taskId).update({
    'status': status.wireName,
    'updatedAt': FieldValue.serverTimestamp(),
  });

  Map<String, Object?> _taskFields(TaskDraft draft) {
    final title = _required(draft.title, 'Task title', ProjectLimits.taskTitle);
    final desc = _optional(
      draft.descriptionMd,
      'Description',
      ProjectLimits.taskDescription,
    );
    if (draft.assigneeIds.length > ProjectLimits.assignees) {
      throw const ProjectsException(
        'A task can have at most ${ProjectLimits.assignees} assignees.',
      );
    }
    if (draft.tagIds.length > ProjectLimits.tags) {
      throw const ProjectsException(
        'A task can have at most ${ProjectLimits.tags} tags.',
      );
    }
    return {
      'title': title,
      'descriptionMd': desc,
      'status': draft.status.wireName,
      'epicId': draft.epicId,
      'assigneeIds': draft.assigneeIds.toSet().toList(),
      'tagIds': draft.tagIds.toSet().toList(),
    };
  }

  // ---- Members ----------------------------------------------------------

  @override
  Stream<List<Member>> watchMembers() =>
      _db.collection('users').snapshots().map((snap) {
        final list = [
          for (final d in snap.docs)
            Member(
              uid: d.id,
              displayName:
                  _nonEmpty(d.data()['displayName']) ??
                  _nonEmpty(d.data()['email']) ??
                  'Member',
            ),
        ];
        list.sort(
          (a, b) => a.displayName.toLowerCase().compareTo(
            b.displayName.toLowerCase(),
          ),
        );
        return list;
      });

  // ---- Comments (T-013) ----------------------------------------------------

  @override
  bool get supportsAttachments => _storage != null;

  CollectionReference<Map<String, dynamic>> _comments(
    String projectId,
    String taskId,
  ) => _sub(projectId, 'tasks').doc(taskId).collection('comments');

  @override
  Stream<List<TaskComment>> watchComments(String projectId, String taskId) =>
      _comments(projectId, taskId).snapshots().map((snap) {
        final list = [
          for (final d in snap.docs)
            TaskComment(
              id: d.id,
              bodyMd: d.data()['bodyMd'] as String? ?? '',
              authorId: d.data()['authorId'] as String? ?? '',
              authorName: d.data()['authorName'] as String?,
              // Pending server timestamp: show as "now".
              createdAt: _time(d.data()['createdAt']) ?? DateTime.now(),
              attachments: [
                for (final raw
                    in (d.data()['attachments'] as List?) ?? const [])
                  ?MessageAttachment.fromMap(raw),
              ],
              mentionIds: _strings(d.data()['mentionIds']),
            ),
        ];
        list.sort((a, b) => a.createdAt!.compareTo(b.createdAt!));
        return list;
      });

  @override
  Future<void> addComment(
    String projectId,
    String taskId, {
    required String bodyMd,
    required ProjectActor author,
    List<PendingAttachment> attachments = const [],
    List<String> mentionIds = const [],
  }) async {
    final body = bodyMd.trim();
    if (body.isEmpty && attachments.isEmpty) {
      throw const ProjectsException('Comment is empty.');
    }
    if (body.length > ProjectLimits.comment) {
      throw const ProjectsException(
        'Comment must be at most ${ProjectLimits.comment} characters.',
      );
    }
    if (attachments.length > AttachmentRules.maxPerMessage) {
      throw const ProjectsException(
        'Attach at most ${AttachmentRules.maxPerMessage} files per comment.',
      );
    }
    for (final a in attachments) {
      final error = AttachmentRules.validate(
        name: a.name,
        mimeType: a.mimeType,
        sizeBytes: a.sizeBytes,
      );
      if (error != null) throw ProjectsException(error);
    }
    final storage = _storage;
    if (attachments.isNotEmpty && storage == null) {
      throw const ProjectsException('Attachments are not available.');
    }

    final commentRef = _comments(projectId, taskId).doc();
    final uploaded = <MessageAttachment>[];
    for (final a in attachments) {
      final bytes = await a.readBytes();
      if (bytes.length > AttachmentRules.maxBytes) {
        throw ProjectsException('${a.name} is larger than 10 MB.');
      }
      final attachmentId = _db.collection('attachments').doc().id;
      final path =
          'projects/$projectId/tasks/$taskId/${commentRef.id}/$attachmentId/'
          '${AttachmentRules.safeFileName(a.name)}';
      final String url;
      try {
        url = await storage!.upload(
          path: path,
          bytes: bytes,
          contentType: a.mimeType,
        );
      } on FirebaseException catch (e) {
        throw ProjectsException(AttachmentRules.uploadError(a.name, e.code));
      }
      uploaded.add(
        MessageAttachment(
          id: attachmentId,
          name: a.name,
          mimeType: a.mimeType,
          sizeBytes: bytes.length,
          storagePath: path,
          downloadUrl: url,
        ),
      );
    }

    // Attachment metadata and the comment land together or not at all.
    final batch = _db.batch();
    for (final a in uploaded) {
      batch.set(_db.collection('attachments').doc(a.id), {
        'storagePath': a.storagePath,
        'name': a.name,
        'mimeType': a.mimeType,
        'sizeBytes': a.sizeBytes,
        'uploadedBy': author.uid,
        'projectId': projectId,
        'taskId': taskId,
        'commentId': commentRef.id,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    batch.set(commentRef, {
      'bodyMd': body,
      'authorId': author.uid,
      'authorName': author.displayName,
      'attachmentIds': [for (final a in uploaded) a.id],
      'attachments': [for (final a in uploaded) a.toMap()],
      'mentionIds': mentionIds.toSet().take(MentionText.maxMentions).toList(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    try {
      await batch.commit();
    } on FirebaseException catch (e) {
      throw ProjectsException(
        e.code == 'permission-denied'
            ? 'The server refused this comment.'
            : "Couldn't post the comment (${e.code}). Try again.",
      );
    }
  }

  // ---- Mapping helpers ---------------------------------------------------

  static Project _project(String id, Map<String, dynamic> d) => Project(
    id: id,
    workspaceId: d['workspaceId'] as String? ?? '',
    name: d['name'] as String? ?? '',
    description: d['description'] as String? ?? '',
    archived: d['archived'] as bool? ?? false,
    channelId: d['channelId'] as String?,
    channelName: d['channelName'] as String?,
    postBoardEvents: d['postBoardEvents'] as bool? ?? true,
    columns: BoardColumns.parse(d['columns']),
    createdBy: d['createdBy'] as String?,
    createdAt: _time(d['createdAt']),
  );

  static Task _task(String projectId, String id, Map<String, dynamic> d) =>
      Task(
        id: id,
        projectId: projectId,
        title: d['title'] as String? ?? '',
        descriptionMd: d['descriptionMd'] as String? ?? '',
        status: TaskStatus.tryParse(d['status']) ?? TaskStatus.backlog,
        epicId: d['epicId'] as String?,
        assigneeIds: _strings(d['assigneeIds']),
        tagIds: _strings(d['tagIds']),
        createdBy: d['createdBy'] as String?,
        // A pending server timestamp reads as null: treat as "just now".
        createdAt: _time(d['createdAt']) ?? DateTime.now(),
        updatedAt: _time(d['updatedAt']),
        archived: d['archived'] as bool? ?? false,
      );

  static DateTime? _time(Object? v) => v is Timestamp ? v.toDate() : null;

  static List<String> _strings(Object? v) => v is List
      ? [
          for (final e in v)
            if (e is String) e,
        ]
      : const [];

  static String? _nonEmpty(Object? v) =>
      v is String && v.trim().isNotEmpty ? v.trim() : null;

  static String _required(String value, String label, int max) {
    final clean = value.trim();
    if (clean.isEmpty) throw ProjectsException('$label is required.');
    if (clean.length > max) {
      throw ProjectsException('$label must be at most $max characters.');
    }
    return clean;
  }

  static String _optional(String value, String label, int max) {
    final clean = value.trim();
    if (clean.length > max) {
      throw ProjectsException('$label must be at most $max characters.');
    }
    return clean;
  }
}
