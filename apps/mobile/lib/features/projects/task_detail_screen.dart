import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import 'package:sebatpm/core/widgets/person_avatar.dart';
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repo = ProjectsScope.maybeOf(context)?.repository;
    if (repo != null && repo != _data?.repository) {
      _data?.removeListener(_changed);
      _data?.dispose();
      _data = ProjectData(repo, widget.projectId)..addListener(_changed);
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
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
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
                        for (final s in TaskStatus.values)
                          if (s != task.status)
                            MenuItemButton(
                              onPressed: () => _move(project, task, s),
                              child: Text(s.label),
                            ),
                      ],
                      builder: (context, controller, _) => OutlinedButton.icon(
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
                  : MarkdownBody(data: task.descriptionMd, softLineBreak: true),
            ),
            if (task.createdBy != null)
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Text(
                  'Created by ${data.nameOf(task.createdBy!)}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
