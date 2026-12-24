import 'package:flutter/material.dart';

import 'package:sebatpm/data/integration/channel_ref.dart';
import 'package:sebatpm/features/projects/data/project_models.dart';
import 'package:sebatpm/features/projects/project_widgets.dart';
import 'package:sebatpm/features/projects/projects_scope.dart';

/// Shows the project's linked channel with a shortcut into Chat (T-021).
class LinkedChannelBar extends StatelessWidget {
  const LinkedChannelBar({super.key, required this.project});

  final Project project;

  @override
  Widget build(BuildContext context) {
    final channelId = project.channelId;
    if (channelId == null) return const SizedBox.shrink();
    final open = ProjectsScope.maybeOf(context)?.onOpenChannel;
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(
          children: [
            Icon(Icons.tag, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Linked to #${project.channelName ?? 'channel'}'
                '${project.postBoardEvents ? ' · board updates posted' : ''}',
                style: theme.textTheme.bodyMedium,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (open != null)
              TextButton(
                onPressed: () => open(channelId),
                child: const Text('Open'),
              ),
          ],
        ),
      ),
    );
  }
}

/// Pick, change or clear the project's linked channel (T-021) and toggle
/// board posts (T-020).
Future<void> showLinkChannelSheet(
  BuildContext context, {
  required ProjectsScope scope,
  required Project project,
}) async {
  final directory = scope.channels;
  if (directory == null) return;
  final stream = directory.watchChannels(scope.workspaceId);
  var postEvents = project.postBoardEvents;
  var busy = false;

  Future<void> run(BuildContext sheet, Future<void> Function() action) async {
    try {
      await action();
      if (sheet.mounted) Navigator.of(sheet).pop();
    } catch (e) {
      if (context.mounted) showProjectsError(context, e);
    }
  }

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => StatefulBuilder(
      builder: (sheet, setState) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(
                  'Linked channel',
                  style: Theme.of(sheet).textTheme.titleMedium,
                ),
              ),
              SwitchListTile(
                title: const Text('Post board updates to the channel'),
                subtitle: const Text('When a task changes column'),
                value: postEvents,
                onChanged: busy
                    ? null
                    : (v) async {
                        setState(() => postEvents = v);
                        try {
                          await scope.repository.setPostBoardEvents(
                            project.id,
                            v,
                          );
                        } catch (e) {
                          setState(() => postEvents = !v);
                          if (context.mounted) showProjectsError(context, e);
                        }
                      },
              ),
              const Divider(height: 1),
              Flexible(
                child: StreamBuilder<List<ChannelRef>>(
                  stream: stream,
                  builder: (sheet, snap) {
                    final channels = snap.data;
                    if (channels == null) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    return ListView(
                      shrinkWrap: true,
                      children: [
                        for (final c in channels)
                          ListTile(
                            leading: const Icon(Icons.tag),
                            title: Text(c.name),
                            trailing: c.channelId == project.channelId
                                ? const Icon(Icons.check)
                                : null,
                            enabled: !busy,
                            onTap: c.channelId == project.channelId
                                ? null
                                : () {
                                    setState(() => busy = true);
                                    run(
                                      sheet,
                                      () => directory.link(
                                        projectId: project.id,
                                        projectName: project.name,
                                        channel: c,
                                      ),
                                    ).whenComplete(() {
                                      if (sheet.mounted) {
                                        setState(() => busy = false);
                                      }
                                    });
                                  },
                          ),
                        if (project.channelId != null)
                          ListTile(
                            leading: const Icon(Icons.link_off),
                            title: const Text('Unlink channel'),
                            enabled: !busy,
                            onTap: () async {
                              final ok = await confirm(
                                sheet,
                                title: 'Unlink channel?',
                                message:
                                    'The project and #${project.channelName} '
                                    'will no longer point to each other.',
                                confirmLabel: 'Unlink',
                              );
                              if (!ok || !sheet.mounted) return;
                              await run(
                                sheet,
                                () => directory.unlink(projectId: project.id),
                              );
                            },
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
