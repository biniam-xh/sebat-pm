import 'package:flutter/material.dart';

import 'package:sebatpm/features/projects/data/project_models.dart';
import 'package:sebatpm/features/projects/project_board_screen.dart';
import 'package:sebatpm/features/projects/project_widgets.dart';
import 'package:sebatpm/features/projects/projects_scope.dart';

/// Projects mode home: the project list (T-007).
///
/// Must not import `features/chat`.
class ProjectsHomeScreen extends StatefulWidget {
  const ProjectsHomeScreen({super.key});

  @override
  State<ProjectsHomeScreen> createState() => _ProjectsHomeScreenState();
}

class _ProjectsHomeScreenState extends State<ProjectsHomeScreen> {
  Stream<List<Project>>? _projects;
  Object? _source;
  bool _showArchived = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = ProjectsScope.maybeOf(context);
    final source = scope == null ? null : (scope.repository, scope.workspaceId);
    if (source != _source) {
      _source = source;
      _projects = scope?.repository.watchProjects(scope.workspaceId);
    }
  }

  Future<void> _create(ProjectsScope scope) async {
    final actor = scope.actor();
    if (actor == null) return;
    Project? created;
    await showProjectDialog(
      context,
      onSave: (name, description) async {
        created = await scope.repository.createProject(
          workspaceId: scope.workspaceId,
          name: name,
          description: description,
          actor: actor,
        );
      },
    );
    final project = created;
    if (project != null && mounted) _open(project.id);
  }

  void _open(String projectId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProjectBoardScreen(projectId: projectId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = ProjectsScope.maybeOf(context);
    final stream = _projects;
    if (scope == null || stream == null) {
      return const Center(child: Text('Projects are not connected.'));
    }
    final theme = Theme.of(context);
    final canCreate = scope.actor() != null;

    return StreamBuilder<List<Project>>(
      stream: stream,
      builder: (context, snapshot) {
        final all = snapshot.data ?? const <Project>[];
        final visible = [
          for (final p in all)
            if (_showArchived || !p.archived) p,
        ];
        final archivedCount = all.where((p) => p.archived).length;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Projects', style: theme.textTheme.titleLarge),
                ),
                if (canCreate)
                  TextButton.icon(
                    onPressed: () => _create(scope),
                    icon: const Icon(Icons.add),
                    label: const Text('New project'),
                  ),
              ],
            ),
            if (archivedCount > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: FilterChip(
                  label: Text('Show archived ($archivedCount)'),
                  selected: _showArchived,
                  onSelected: (v) => setState(() => _showArchived = v),
                ),
              ),
            const SizedBox(height: 8),
            if (snapshot.hasError)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text("Couldn't load projects.")),
              )
            else if (!snapshot.hasData)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (visible.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  children: [
                    Icon(
                      Icons.folder_open,
                      size: 48,
                      color: theme.colorScheme.outline,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No projects yet.',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      canCreate
                          ? 'Create one to start planning work.'
                          : 'Sign in to create a project.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              )
            else
              for (final p in visible)
                _ProjectCard(project: p, onTap: () => _open(p.id)),
          ],
        );
      },
    );
  }
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({required this.project, required this.onTap});

  final Project project;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      key: ValueKey('project-${project.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  project.archived
                      ? Icons.inventory_2_outlined
                      : Icons.folder_outlined,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(project.name, style: theme.textTheme.titleMedium),
                    if (project.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        project.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                    if (project.archived || project.channelName != null) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        children: [
                          if (project.archived)
                            Text(
                              'Archived',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.outline,
                              ),
                            ),
                          if (project.channelName != null)
                            Text(
                              '#${project.channelName}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.primary,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
