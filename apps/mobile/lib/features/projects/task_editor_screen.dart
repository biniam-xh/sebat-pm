import 'package:flutter/material.dart';

import 'package:sebatpm/core/widgets/person_avatar.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/features/projects/data/project_data.dart';
import 'package:sebatpm/features/projects/data/project_models.dart';
import 'package:sebatpm/features/projects/project_widgets.dart';
import 'package:sebatpm/features/projects/projects_scope.dart';

/// Create or edit a task (T-010): title, description, status, epic,
/// assignees and tags.
class TaskEditorScreen extends StatefulWidget {
  const TaskEditorScreen({
    super.key,
    required this.projectId,
    this.taskId,
    this.initialStatus = TaskStatus.backlog,
  });

  final String projectId;

  /// Null to create a new task.
  final String? taskId;
  final TaskStatus initialStatus;

  @override
  State<TaskEditorScreen> createState() => _TaskEditorScreenState();
}

class _TaskEditorScreenState extends State<TaskEditorScreen> {
  ProjectData? _data;
  final _title = TextEditingController();
  final _description = TextEditingController();
  late TaskStatus _status = widget.initialStatus;
  String? _epicId;
  final Set<String> _assignees = {};
  final Set<String> _tags = {};
  bool _loadedExisting = false;
  bool _saving = false;
  String? _error;

  bool get _isNew => widget.taskId == null;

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
    final data = _data;
    if (!_isNew && !_loadedExisting && data != null && data.ready) {
      final task = data.task(widget.taskId!);
      if (task != null) {
        _loadedExisting = true;
        _title.text = task.title;
        _description.text = task.descriptionMd;
        _status = task.status;
        _epicId = task.epicId;
        _assignees.addAll(task.assigneeIds);
        _tags.addAll(task.tagIds);
      }
    }
    // A new task starts in a column the board actually shows (T-025).
    final columns = data?.project?.columns;
    if (_isNew && columns != null && !columns.contains(_status)) {
      _status = columns.first;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _data?.removeListener(_changed);
    _data?.dispose();
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final scope = ProjectsScope.maybeOf(context);
    final actor = scope?.actor();
    if (scope == null || actor == null) return;
    final draft = TaskDraft(
      title: _title.text,
      descriptionMd: _description.text,
      status: _status,
      epicId: _epicId,
      assigneeIds: _assignees.toList(),
      tagIds: _tags.toList(),
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_isNew) {
        await scope.repository.createTask(
          widget.projectId,
          draft,
          actor: actor,
        );
      } else {
        await scope.repository.updateTask(
          widget.projectId,
          widget.taskId!,
          draft,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ProjectsException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = "Couldn't save the task. Try again.");
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _newTag() async {
    final scope = ProjectsScope.maybeOf(context);
    if (scope == null) return;
    Tag? created;
    await showTagDialog(
      context,
      onSave: (name, color) async {
        created = await scope.repository.createTag(
          widget.projectId,
          name: name,
          color: color,
        );
      },
    );
    final tag = created;
    if (tag != null && mounted) setState(() => _tags.add(tag.id));
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final theme = Theme.of(context);
    final loading =
        data == null ||
        !data.ready ||
        (!_isNew && !_loadedExisting && data.task(widget.taskId!) != null);
    final missing =
        data != null &&
        data.ready &&
        !_isNew &&
        !_loadedExisting &&
        data.task(widget.taskId!) == null;

    Widget section(String label) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(label, style: theme.textTheme.labelLarge),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'New task' : 'Edit task'),
        actions: [
          TextButton(
            onPressed: _saving || loading || missing ? null : _save,
            child: const Text('Save'),
          ),
        ],
      ),
      body: missing
          ? const Center(child: Text('This task no longer exists.'))
          : loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              top: false,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  if (_saving) const LinearProgressIndicator(),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _error!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  TextField(
                    key: const ValueKey('task-title'),
                    controller: _title,
                    autofocus: _isNew,
                    maxLength: ProjectLimits.taskTitle,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Title'),
                  ),
                  TextField(
                    key: const ValueKey('task-description'),
                    controller: _description,
                    minLines: 3,
                    maxLines: 10,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Description (optional, markdown)',
                      alignLabelWithHint: true,
                    ),
                  ),
                  section('Status'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s
                          in data.project?.statusChoices(_status) ??
                              TaskStatus.values)
                        ChoiceChip(
                          label: Text(s.label),
                          selected: _status == s,
                          onSelected: (_) => setState(() => _status = s),
                        ),
                    ],
                  ),
                  section('Epic'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('None'),
                        selected: _epicId == null,
                        onSelected: (_) => setState(() => _epicId = null),
                      ),
                      for (final e in data.epics)
                        ChoiceChip(
                          avatar: e.color == null
                              ? null
                              : CircleAvatar(
                                  backgroundColor: Color(e.color!),
                                  radius: 6,
                                ),
                          label: Text(e.title),
                          selected: _epicId == e.id,
                          onSelected: (_) => setState(() => _epicId = e.id),
                        ),
                    ],
                  ),
                  if (data.epics.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Add epics from the project menu → Epics & tags.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  section('Assignees'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in data.members)
                        FilterChip(
                          avatar: PersonAvatar(
                            uid: m.uid,
                            name: m.displayName,
                            radius: 12,
                          ),
                          label: Text(m.displayName),
                          selected: _assignees.contains(m.uid),
                          onSelected: (v) => setState(
                            () => v
                                ? _assignees.add(m.uid)
                                : _assignees.remove(m.uid),
                          ),
                        ),
                    ],
                  ),
                  section('Tags'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in data.tags)
                        FilterChip(
                          avatar: CircleAvatar(
                            backgroundColor: Color(t.color),
                            radius: 6,
                          ),
                          label: Text(t.name),
                          selected: _tags.contains(t.id),
                          onSelected: (v) => setState(
                            () => v ? _tags.add(t.id) : _tags.remove(t.id),
                          ),
                        ),
                      ActionChip(
                        avatar: const Icon(Icons.add, size: 18),
                        label: const Text('New tag'),
                        onPressed: _newTag,
                      ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}
