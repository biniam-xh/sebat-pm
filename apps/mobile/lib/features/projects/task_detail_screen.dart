import 'package:flutter/material.dart';

import 'package:sebatpm/core/widgets/people_scope.dart';
import 'package:sebatpm/core/widgets/person_avatar.dart';
import 'package:sebatpm/core/widgets/rich_composer.dart';
import 'package:sebatpm/core/widgets/rich_views.dart';
import 'package:sebatpm/data/content/rich_content.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/features/projects/data/project_data.dart';
import 'package:sebatpm/features/projects/data/project_models.dart';
import 'package:sebatpm/features/projects/data/task_mover.dart';
import 'package:sebatpm/features/projects/project_widgets.dart';
import 'package:sebatpm/features/projects/projects_scope.dart';
import 'package:sebatpm/features/projects/task_editor_screen.dart';

/// Task detail (T-010); also the target of chat task chips (T-019).
class TaskDetailScreen extends StatefulWidget {
  const TaskDetailScreen({
    super.key,
    required this.projectId,
    required this.taskId,
  });

  final String projectId;
  final String taskId;

  @override
  State<TaskDetailScreen> createState() => _TaskDetailScreenState();
}

class _TaskDetailScreenState extends State<TaskDetailScreen> {
  ProjectData? _data;
  bool _moving = false;
  Stream<List<TaskComment>>? _comments;
  Stream<List<PersonRef>>? _mentionables;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repo = ProjectsScope.maybeOf(context)?.repository;
    if (repo != null && repo != _data?.repository) {
      _data?.removeListener(_changed);
      _data?.dispose();
      _data = ProjectData(repo, widget.projectId)..addListener(_changed);
      _comments = repo.watchComments(widget.projectId, widget.taskId);
      _mentionables = repo.watchMembers().map(
        (members) => [
          for (final m in members)
            PersonRef(uid: m.uid, displayName: m.displayName),
        ],
      );
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _data?.removeListener(_changed);
    _data?.dispose();
    super.dispose();
  }

  Future<void> _move(Project project, Task task, TaskStatus to) async {
    final scope = ProjectsScope.maybeOf(context);
    final actor = scope?.actor();
    if (scope == null || actor == null) return;
    setState(() => _moving = true);
    try {
      await TaskMover(
        repository: scope.repository,
        poster: scope.poster,
      ).move(project: project, task: task, to: to, actor: actor);
    } catch (e) {
      if (mounted) {
        showProjectsError(
          context,
          e is ProjectsException
              ? e
              : const ProjectsException("Couldn't move the task."),
        );
      }
    } finally {
      if (mounted) setState(() => _moving = false);
    }
  }

  void _edit() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => TaskEditorScreen(
          projectId: widget.projectId,
          taskId: widget.taskId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = ProjectsScope.maybeOf(context);
    final data = _data;
    final theme = Theme.of(context);

    Widget plain(String text) => Scaffold(
      appBar: AppBar(title: const Text('Task')),
      body: Center(child: Text(text)),
    );

    if (scope == null || data == null) {
      return plain('Projects are not connected.');
    }
    if (data.error != null && !data.ready) {
      return plain("Couldn't load this task.");
    }
    if (!data.ready) {
      return Scaffold(
        appBar: AppBar(title: const Text('Task')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final project = data.project;
    final task = data.task(widget.taskId);
    if (project == null || task == null) {
      return plain('This task no longer exists.');
    }
    final canEdit = scope.actor() != null;
    final epic = data.epic(task.epicId);
    final tags = [for (final id in task.tagIds) ?data.tag(id)];

    Widget field(String label, Widget child) => Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );

    final none = Text('None', style: theme.textTheme.bodyMedium);

    return Scaffold(
      appBar: AppBar(
        title: Text(project.name, overflow: TextOverflow.ellipsis),
        actions: [
          if (canEdit)
            IconButton(
              tooltip: 'Edit task',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _edit,
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              children: [
                Text(task.title, style: theme.textTheme.headlineSmall),
                field(
                  'Status',
                  Row(
                    children: [
                      StatusChip(status: task.status),
                      const Spacer(),
                      if (canEdit)
                        MenuAnchor(
                          menuChildren: [
                            for (final s in project.statusChoices(task.status))
                              if (s != task.status)
                                MenuItemButton(
                                  onPressed: () => _move(project, task, s),
                                  child: Text(s.label),
                                ),
                          ],
                          builder: (context, controller, _) =>
                              OutlinedButton.icon(
                                onPressed: _moving
                                    ? null
                                    : () => controller.isOpen
                                          ? controller.close()
                                          : controller.open(),
                                icon: const Icon(Icons.swap_horiz),
                                label: const Text('Move to'),
                              ),
                        ),
                    ],
                  ),
                ),
                field(
                  'Epic',
                  epic == null
                      ? none
                      : Row(
                          children: [
                            if (epic.color != null) ...[
                              CircleAvatar(
                                radius: 6,
                                backgroundColor: Color(epic.color!),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Text(epic.title, style: theme.textTheme.bodyLarge),
                          ],
                        ),
                ),
                field(
                  'Assignees',
                  task.assigneeIds.isEmpty
                      ? none
                      : Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final uid in task.assigneeIds)
                              Chip(
                                avatar: PersonAvatar(
                                  uid: uid,
                                  name: data.nameOf(uid),
                                  radius: 12,
                                ),
                                label: Text(data.nameOf(uid)),
                              ),
                          ],
                        ),
                ),
                field(
                  'Tags',
                  tags.isEmpty
                      ? none
                      : Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final t in tags) TagChip(tag: t, dense: false),
                          ],
                        ),
                ),
                field(
                  'Description',
                  task.descriptionMd.trim().isEmpty
                      ? none
                      : RichMarkdown(data: task.descriptionMd),
                ),
                if (task.createdBy != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: Text(
                      'Created by ${data.nameOf(task.createdBy!)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                const Divider(height: 40),
                Text('Comments', style: theme.textTheme.titleMedium),
                _CommentList(stream: _comments, myUid: scope.actor()?.uid),
              ],
            ),
          ),
          const Divider(height: 1),
          RichComposer(
            hintText: 'Add a comment',
            enabled: canEdit,
            canAttach: scope.repository.supportsAttachments,
            pickAttachments: scope.pickAttachments,
            members: _mentionables ?? const Stream.empty(),
            myUid: scope.actor()?.uid,
            onSend: (body, attachments, mentionIds) {
              final actor = scope.actor();
              if (actor == null) {
                throw const ProjectsException('Sign in to comment.');
              }
              return scope.repository.addComment(
                widget.projectId,
                widget.taskId,
                bodyMd: body,
                author: actor,
                attachments: attachments,
                mentionIds: mentionIds,
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Task comment thread (T-013): markdown, mentions, attachments.
class _CommentList extends StatelessWidget {
  const _CommentList({required this.stream, required this.myUid});

  final Stream<List<TaskComment>>? stream;
  final String? myUid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localizations = MaterialLocalizations.of(context);
    return StreamBuilder<List<TaskComment>>(
      stream: stream,
      builder: (context, snap) {
        if (snap.hasError) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text("Couldn't load comments."),
          );
        }
        final comments = snap.data;
        if (comments == null) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (comments.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No comments yet. Type @ to mention someone.',
              style: theme.textTheme.bodyMedium,
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final c in comments)
              _CommentTile(
                comment: c,
                mentionsMe: myUid != null && c.mentionIds.contains(myUid),
                when: c.createdAt == null
                    ? ''
                    : '${localizations.formatShortDate(c.createdAt!.toLocal())}'
                          ' · ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(c.createdAt!.toLocal()))}',
              ),
          ],
        );
      },
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    required this.mentionsMe,
    required this.when,
  });

  final TaskComment comment;
  final bool mentionsMe;
  final String when;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The author's current name (T-006), else the one saved with it.
    final name =
        PeopleScope.profileOf(context, comment.authorId)?.displayName ??
        ((comment.authorName?.trim().isNotEmpty ?? false)
            ? comment.authorName!.trim()
            : 'Unknown');
    return Container(
      key: ValueKey('comment-${comment.id}'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(8),
      decoration: mentionsMe
          ? BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
              border: Border(
                left: BorderSide(color: theme.colorScheme.primary, width: 3),
              ),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PersonAvatar(uid: comment.authorId, name: name),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        style: theme.textTheme.titleSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(when, style: theme.textTheme.bodySmall),
                  ],
                ),
                const SizedBox(height: 2),
                if (comment.bodyMd.isNotEmpty)
                  RichMarkdown(data: comment.bodyMd),
                for (final a in comment.attachments)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: AttachmentView(attachment: a),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
