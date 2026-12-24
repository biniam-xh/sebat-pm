import 'dart:async';

import 'package:flutter/material.dart';

import 'package:sebatpm/core/widgets/person_avatar.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/features/projects/data/project_data.dart';
import 'package:sebatpm/features/projects/data/project_models.dart';
import 'package:sebatpm/features/projects/data/task_mover.dart';
import 'package:sebatpm/features/projects/project_labels_screen.dart';
import 'package:sebatpm/features/projects/project_link.dart';
import 'package:sebatpm/features/projects/project_widgets.dart';
import 'package:sebatpm/features/projects/projects_scope.dart';
import 'package:sebatpm/features/projects/task_detail_screen.dart';
import 'package:sebatpm/features/projects/task_editor_screen.dart';

/// Kanban board for one project (T-011) with filters (T-012).
class ProjectBoardScreen extends StatefulWidget {
  const ProjectBoardScreen({super.key, required this.projectId});

  final String projectId;

  @override
  State<ProjectBoardScreen> createState() => _ProjectBoardScreenState();
}

class _ProjectBoardScreenState extends State<ProjectBoardScreen> {
  ProjectData? _data;
  TaskFilter _filter = const TaskFilter();

  /// Optimistic column for tasks whose move is still being saved.
  final Map<String, TaskStatus> _pending = {};

  final _hScroll = ScrollController();
  Timer? _edgeTimer;
  double _edgeSpeed = 0;

  static const columnWidth = 272.0;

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
    _edgeTimer?.cancel();
    _hScroll.dispose();
    _data?.removeListener(_changed);
    _data?.dispose();
    super.dispose();
  }

  // ---- Drag helpers -------------------------------------------------------

  /// Scrolls the board while a dragged card is held near a screen edge.
  void _onDragUpdate(Offset global) {
    final width = MediaQuery.sizeOf(context).width;
    const edge = 56.0;
    _edgeSpeed = global.dx < edge
        ? -14
        : global.dx > width - edge
        ? 14
        : 0;
    if (_edgeSpeed == 0) {
      _stopEdgeScroll();
      return;
    }
    _edgeTimer ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!_hScroll.hasClients) return;
      final pos = _hScroll.position;
      final target = (pos.pixels + _edgeSpeed).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      if (target != pos.pixels) _hScroll.jumpTo(target);
    });
  }

  void _stopEdgeScroll() {
    _edgeTimer?.cancel();
    _edgeTimer = null;
  }

  Future<void> _move(ProjectsScope scope, Task task, TaskStatus to) async {
    final project = _data?.project;
    final actor = scope.actor();
    if (project == null || actor == null || task.status == to) return;
    setState(() => _pending[task.id] = to);
    try {
      await TaskMover(
        repository: scope.repository,
        poster: scope.poster,
      ).move(project: project, task: task, to: to, actor: actor);
    } on ProjectsException catch (e) {
      // Saved, but the channel post failed: keep the move, tell the user.
      if (mounted) showProjectsError(context, e);
    } catch (e) {
      if (!mounted) return;
      setState(() => _pending.remove(task.id));
      showProjectsError(
        context,
        const ProjectsException("Couldn't move the task."),
      );
    }
  }

  // ---- Navigation ---------------------------------------------------------

  void _openTask(String taskId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            TaskDetailScreen(projectId: widget.projectId, taskId: taskId),
      ),
    );
  }

  void _addTask(TaskStatus status) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => TaskEditorScreen(
          projectId: widget.projectId,
          initialStatus: status,
        ),
      ),
    );
  }

  Future<void> _onMenu(
    ProjectsScope scope,
    Project project,
    String action,
  ) async {
    switch (action) {
      case 'edit':
        await showProjectDialog(
          context,
          initial: project,
          onSave: (name, description) => scope.repository.updateProject(
            project.id,
            name: name,
            description: description,
          ),
        );
      case 'labels':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ProjectLabelsScreen(projectId: project.id),
          ),
        );
      case 'link':
        await showLinkChannelSheet(context, scope: scope, project: project);
      case 'columns':
        final counts = <TaskStatus, int>{};
        for (final t in _data?.tasks ?? const <Task>[]) {
          counts[t.status] = (counts[t.status] ?? 0) + 1;
        }
        final picked = await showBoardColumnsDialog(
          context,
          current: project.columns,
          taskCounts: counts,
        );
        if (picked == null) return;
        try {
          await scope.repository.setColumns(project.id, picked);
        } catch (e) {
          if (mounted) showProjectsError(context, e);
        }
      case 'archive':
        final ok = await confirm(
          context,
          title: 'Archive project?',
          message:
              '"${project.name}" will be hidden from the project list. You can '
              'restore it from "Show archived".',
          confirmLabel: 'Archive',
        );
        if (!ok) return;
        try {
          await scope.repository.setArchived(project.id, true);
          if (mounted) Navigator.of(context).maybePop();
        } catch (e) {
          if (mounted) showProjectsError(context, e);
        }
      case 'restore':
        try {
          await scope.repository.setArchived(project.id, false);
        } catch (e) {
          if (mounted) showProjectsError(context, e);
        }
    }
  }

  // ---- Filters ------------------------------------------------------------

  Future<void> _pickAssignees(ProjectData data) async {
    final picked = await pickMany(
      context,
      title: 'Filter by assignee',
      options: [
        for (final m in data.members)
          PickOption(
            id: m.uid,
            label: m.displayName,
            leading: PersonAvatar(uid: m.uid, name: m.displayName, radius: 14),
          ),
      ],
      selected: _filter.assigneeIds,
    );
    if (picked != null) {
      setState(() => _filter = _filter.copyWith(assigneeIds: picked));
    }
  }

  Future<void> _pickTags(ProjectData data) async {
    final picked = await pickMany(
      context,
      title: 'Filter by tag',
      options: [
        for (final t in data.tags)
          PickOption(
            id: t.id,
            label: t.name,
            leading: TagChip(tag: t),
          ),
      ],
      selected: _filter.tagIds,
      emptyText: 'This project has no tags yet.',
    );
    if (picked != null) {
      setState(() => _filter = _filter.copyWith(tagIds: picked));
    }
  }

  // ---- Build --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final scope = ProjectsScope.maybeOf(context);
    final data = _data;
    if (scope == null || data == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Projects are not connected.')),
      );
    }
    if (data.error != null && !data.ready) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text("Couldn't load this project.")),
      );
    }
    if (!data.ready) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final project = data.project;
    if (project == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This project no longer exists.')),
      );
    }

    final myUid = scope.actor()?.uid;
    final canEdit = myUid != null;

    // Apply optimistic moves; drop them once the server agrees.
    final all = <Task>[];
    for (final t in data.tasks!) {
      final pending = _pending[t.id];
      if (pending != null && pending == t.status) _pending.remove(t.id);
      all.add(
        pending == null || pending == t.status
            ? t
            : t.copyWith(status: pending),
      );
    }
    final shown = _filter.apply(all, myUid: myUid);

    return Scaffold(
      appBar: AppBar(
        title: Text(project.name, overflow: TextOverflow.ellipsis),
        actions: [
          if (canEdit)
            PopupMenuButton<String>(
              tooltip: 'Project menu',
              onSelected: (a) => _onMenu(scope, project, a),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('Edit project')),
                const PopupMenuItem(
                  value: 'labels',
                  child: Text('Epics & tags'),
                ),
                const PopupMenuItem(
                  value: 'columns',
                  child: Text('Board columns'),
                ),
                if (scope.channels != null)
                  PopupMenuItem(
                    value: 'link',
                    child: Text(
                      project.channelId == null
                          ? 'Link a channel'
                          : 'Change linked channel',
                    ),
                  ),
                PopupMenuItem(
                  value: project.archived ? 'restore' : 'archive',
                  child: Text(
                    project.archived ? 'Restore project' : 'Archive project',
                  ),
                ),
              ],
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (project.archived)
            Material(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('This project is archived.'),
                trailing: canEdit
                    ? TextButton(
                        onPressed: () => _onMenu(scope, project, 'restore'),
                        child: const Text('Restore'),
                      )
                    : null,
              ),
            ),
          LinkedChannelBar(project: project),
          _FilterBar(
            filter: _filter,
            canFilterMine: myUid != null,
            shownCount: shown.length,
            totalCount: all.length,
            onMine: (v) =>
                setState(() => _filter = _filter.copyWith(assignedToMe: v)),
            onAssignees: () => _pickAssignees(data),
            onTags: () => _pickTags(data),
            onClear: () => setState(() => _filter = const TaskFilter()),
          ),
          const Divider(height: 1),
          Expanded(
            // Keep the columns' "Add task" buttons clear of the phone's
            // gesture/home bar.
            child: SafeArea(
              top: false,
              child: ListView(
                controller: _hScroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(12),
                children: [
                  for (final status in project.columns)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: SizedBox(
                        width: columnWidth,
                        child: _BoardColumn(
                          status: status,
                          tasks: [
                            for (final t in shown)
                              if (t.status == status) t,
                          ],
                          data: data,
                          canEdit: canEdit,
                          onDrop: (task) => _move(scope, task, status),
                          onAdd: () => _addTask(status),
                          onOpen: _openTask,
                          onDragUpdate: _onDragUpdate,
                          onDragEnd: _stopEdgeScroll,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.filter,
    required this.canFilterMine,
    required this.shownCount,
    required this.totalCount,
    required this.onMine,
    required this.onAssignees,
    required this.onTags,
    required this.onClear,
  });

  final TaskFilter filter;
  final bool canFilterMine;
  final int shownCount;
  final int totalCount;
  final ValueChanged<bool> onMine;
  final VoidCallback onAssignees;
  final VoidCallback onTags;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    String withCount(String label, int n) => n == 0 ? label : '$label ($n)';
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        children: [
          if (canFilterMine) ...[
            FilterChip(
              label: const Text('Assigned to me'),
              selected: filter.assignedToMe,
              onSelected: onMine,
            ),
            const SizedBox(width: 8),
          ],
          FilterChip(
            avatar: const Icon(Icons.person_outline, size: 18),
            label: Text(withCount('Assignees', filter.assigneeIds.length)),
            selected: filter.assigneeIds.isNotEmpty,
            onSelected: (_) => onAssignees(),
          ),
          const SizedBox(width: 8),
          FilterChip(
            avatar: const Icon(Icons.sell_outlined, size: 18),
            label: Text(withCount('Tags', filter.tagIds.length)),
            selected: filter.tagIds.isNotEmpty,
            onSelected: (_) => onTags(),
          ),
          if (!filter.isEmpty) ...[
            const SizedBox(width: 8),
            TextButton(onPressed: onClear, child: const Text('Clear')),
            Text(
              '$shownCount of $totalCount',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _BoardColumn extends StatelessWidget {
  const _BoardColumn({
    required this.status,
    required this.tasks,
    required this.data,
    required this.canEdit,
    required this.onDrop,
    required this.onAdd,
    required this.onOpen,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final TaskStatus status;
  final List<Task> tasks;
  final ProjectData data;
  final bool canEdit;
  final ValueChanged<Task> onDrop;
  final VoidCallback onAdd;
  final ValueChanged<String> onOpen;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DragTarget<Task>(
      key: ValueKey('column-${status.wireName}'),
      onWillAcceptWithDetails: (d) => d.data.status != status,
      onAcceptWithDetails: (d) => onDrop(d.data),
      builder: (context, candidates, _) {
        final hovering = candidates.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            color: hovering
                ? scheme.primaryContainer.withValues(alpha: 0.5)
                : scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: hovering ? scheme.primary : scheme.outlineVariant,
              width: hovering ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: StatusChip.colorFor(status),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      status.label.toUpperCase(),
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${tasks.length}',
                        style: theme.textTheme.labelMedium,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: tasks.isEmpty
                    ? Center(
                        child: Text(
                          hovering ? 'Drop here' : 'No tasks',
                          style: theme.textTheme.bodySmall,
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                        itemCount: tasks.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final task = tasks[i];
                          final card = _TaskCard(
                            task: task,
                            data: data,
                            onTap: () => onOpen(task.id),
                          );
                          if (!canEdit) return card;
                          return LongPressDraggable<Task>(
                            data: task,
                            onDragUpdate: (d) => onDragUpdate(d.globalPosition),
                            onDragEnd: (_) => onDragEnd(),
                            onDraggableCanceled: (_, _) => onDragEnd(),
                            feedback: SizedBox(
                              width: _ProjectBoardScreenState.columnWidth - 16,
                              child: Material(
                                elevation: 8,
                                borderRadius: BorderRadius.circular(8),
                                child: _TaskCard(task: task, data: data),
                              ),
                            ),
                            childWhenDragging: Opacity(
                              opacity: 0.35,
                              child: card,
                            ),
                            child: card,
                          );
                        },
                      ),
              ),
              if (canEdit)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                  child: TextButton.icon(
                    key: ValueKey('add-${status.wireName}'),
                    onPressed: onAdd,
                    icon: const Icon(Icons.add),
                    label: const Text('Add task'),
                    style: TextButton.styleFrom(
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({required this.task, required this.data, this.onTap});

  final Task task;
  final ProjectData data;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final epic = data.epic(task.epicId);
    final tags = [for (final id in task.tagIds) ?data.tag(id)];
    final epicColor = epic?.color == null ? null : Color(epic!.color!);

    return Material(
      key: ValueKey('task-${task.id}'),
      color: scheme.surface,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border(
              left: BorderSide(
                color: epicColor ?? scheme.outlineVariant,
                width: epicColor == null ? 1 : 4,
              ),
              top: BorderSide(color: scheme.outlineVariant),
              right: BorderSide(color: scheme.outlineVariant),
              bottom: BorderSide(color: scheme.outlineVariant),
            ),
          ),
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (epic != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    epic.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: epicColor ?? scheme.outline,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              Text(task.title, style: theme.textTheme.bodyLarge),
              if (tags.isNotEmpty || task.assigneeIds.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [for (final t in tags) TagChip(tag: t)],
                      ),
                    ),
                    for (final uid in task.assigneeIds.take(3))
                      Padding(
                        padding: const EdgeInsets.only(left: 2),
                        child: Tooltip(
                          message: data.nameOf(uid),
                          child: PersonAvatar(
                            uid: uid,
                            name: data.nameOf(uid),
                            radius: 11,
                          ),
                        ),
                      ),
                    if (task.assigneeIds.length > 3)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Text(
                          '+${task.assigneeIds.length - 3}',
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One choice in [pickMany].
class PickOption {
  const PickOption({required this.id, required this.label, this.leading});

  final String id;
  final String label;
  final Widget? leading;
}

/// Bottom sheet multi-select. Returns null when dismissed.
Future<Set<String>?> pickMany(
  BuildContext context, {
  required String title,
  required List<PickOption> options,
  required Set<String> selected,
  String emptyText = 'Nothing to choose from yet.',
}) {
  final current = {...selected};
  return showModalBottomSheet<Set<String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    if (current.isNotEmpty)
                      TextButton(
                        onPressed: () => setState(current.clear),
                        child: const Text('Clear'),
                      ),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(current),
                      child: const Text('Done'),
                    ),
                  ],
                ),
              ),
              if (options.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(emptyText, textAlign: TextAlign.center),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final o in options)
                        CheckboxListTile(
                          value: current.contains(o.id),
                          secondary: o.leading,
                          title: Text(o.label),
                          onChanged: (v) => setState(
                            () => v == true
                                ? current.add(o.id)
                                : current.remove(o.id),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Picks which status columns the board shows (T-025). A column that still
/// has tasks cannot be turned off; at least [BoardColumns.minCount] stay on.
Future<List<TaskStatus>?> showBoardColumnsDialog(
  BuildContext context, {
  required List<TaskStatus> current,
  required Map<TaskStatus, int> taskCounts,
}) {
  final on = {...current};
  return showDialog<List<TaskStatus>>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, setState) {
        final tooFew = on.length < BoardColumns.minCount;
        return AlertDialog(
          title: const Text('Board columns'),
          contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final s in TaskStatus.values)
                Builder(
                  builder: (context) {
                    final count = taskCounts[s] ?? 0;
                    final locked = on.contains(s) && count > 0;
                    return CheckboxListTile(
                      key: ValueKey('column-toggle-${s.wireName}'),
                      value: on.contains(s),
                      title: Text(s.label),
                      subtitle: locked
                          ? Text(
                              '$count ${count == 1 ? 'task' : 'tasks'}: '
                              'move them first to hide this column',
                            )
                          : null,
                      secondary: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: StatusChip.colorFor(s),
                          shape: BoxShape.circle,
                        ),
                      ),
                      onChanged: locked
                          ? null
                          : (v) => setState(
                              () => v == true ? on.add(s) : on.remove(s),
                            ),
                    );
                  },
                ),
              if (tooFew)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    'Keep at least ${BoardColumns.minCount} columns.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: tooFew
                  ? null
                  : () => Navigator.of(dialog).pop([
                      for (final s in TaskStatus.values)
                        if (on.contains(s)) s,
                    ]),
              child: const Text('Save'),
            ),
          ],
        );
      },
    ),
  );
}
