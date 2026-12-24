import 'package:flutter/material.dart';

import 'package:sebatpm/features/projects/data/project_data.dart';
import 'package:sebatpm/features/projects/project_widgets.dart';
import 'package:sebatpm/features/projects/projects_scope.dart';

/// Manage a project's epics (T-008) and tags (T-009).
class ProjectLabelsScreen extends StatefulWidget {
  const ProjectLabelsScreen({super.key, required this.projectId});

  final String projectId;

  @override
  State<ProjectLabelsScreen> createState() => _ProjectLabelsScreenState();
}

class _ProjectLabelsScreenState extends State<ProjectLabelsScreen>
    with SingleTickerProviderStateMixin {
  ProjectData? _data;
  late final TabController _tabs = TabController(length: 2, vsync: this)
    ..addListener(() => setState(() {}));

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
    _tabs.dispose();
    _data?.removeListener(_changed);
    _data?.dispose();
    super.dispose();
  }

  Future<void> _addEpic(ProjectsScope scope) => showEpicDialog(
    context,
    onSave: (title, description, color) => scope.repository.createEpic(
      widget.projectId,
      title: title,
      description: description,
      color: color,
    ),
  );

  Future<void> _addTag(ProjectsScope scope) => showTagDialog(
    context,
    onSave: (name, color) =>
        scope.repository.createTag(widget.projectId, name: name, color: color),
  );

  @override
  Widget build(BuildContext context) {
    final scope = ProjectsScope.maybeOf(context);
    final data = _data;
    final theme = Theme.of(context);
    final canEdit = scope?.actor() != null;

    Widget empty(String text) => Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(text, textAlign: TextAlign.center),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(data?.project?.name ?? 'Epics & tags'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Epics'),
            Tab(text: 'Tags'),
          ],
        ),
      ),
      floatingActionButton: scope == null || !canEdit
          ? null
          : FloatingActionButton.extended(
              onPressed: () =>
                  _tabs.index == 0 ? _addEpic(scope) : _addTag(scope),
              icon: const Icon(Icons.add),
              label: Text(_tabs.index == 0 ? 'New epic' : 'New tag'),
            ),
      body: scope == null || data == null
          ? const Center(child: Text('Projects are not connected.'))
          : TabBarView(
              controller: _tabs,
              children: [
                data.epics.isEmpty
                    ? empty(
                        'No epics yet. Epics group related tasks, '
                        'like "Onboarding" or "Payments".',
                      )
                    : ListView(
                        padding: const EdgeInsets.only(bottom: 88),
                        children: [
                          for (final e in data.epics)
                            ListTile(
                              leading: CircleAvatar(
                                radius: 10,
                                backgroundColor: e.color == null
                                    ? theme.colorScheme.outlineVariant
                                    : Color(e.color!),
                              ),
                              title: Text(e.title),
                              subtitle: e.description.isEmpty
                                  ? null
                                  : Text(
                                      e.description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                              trailing: canEdit
                                  ? const Icon(Icons.edit_outlined)
                                  : null,
                              onTap: !canEdit
                                  ? null
                                  : () => showEpicDialog(
                                      context,
                                      initial: e,
                                      onSave: (title, description, color) =>
                                          scope.repository.updateEpic(
                                            widget.projectId,
                                            e.id,
                                            title: title,
                                            description: description,
                                            color: color,
                                          ),
                                    ),
                            ),
                        ],
                      ),
                data.tags.isEmpty
                    ? empty(
                        'No tags yet. Tags label tasks across epics, '
                        'like "Backend" or "UI/UX".',
                      )
                    : ListView(
                        padding: const EdgeInsets.only(bottom: 88),
                        children: [
                          for (final t in data.tags)
                            ListTile(
                              leading: TagChip(tag: t, dense: false),
                              trailing: canEdit
                                  ? const Icon(Icons.edit_outlined)
                                  : null,
                              onTap: !canEdit
                                  ? null
                                  : () => showTagDialog(
                                      context,
                                      initial: t,
                                      onSave: (name, color) =>
                                          scope.repository.updateTag(
                                            widget.projectId,
                                            t.id,
                                            name: name,
                                            color: color,
                                          ),
                                    ),
                            ),
                        ],
                      ),
              ],
            ),
    );
  }
}
