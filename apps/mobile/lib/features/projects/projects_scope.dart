import 'package:flutter/widgets.dart';

import 'package:sebatpm/data/content/attachment_storage.dart';
import 'package:sebatpm/data/content/rich_content.dart';
import 'package:sebatpm/data/integration/board_channel_poster.dart';
import 'package:sebatpm/data/integration/channel_directory.dart';
import 'package:sebatpm/features/projects/data/project_models.dart';
import 'package:sebatpm/features/projects/data/projects_repository.dart';

/// Gives Projects screens (including pushed routes) their dependencies.
///
/// Integration pieces (channel list, linking, board posts, opening a channel)
/// arrive as contracts from `data/integration`, never Chat widgets.
class ProjectsScope extends InheritedWidget {
  const ProjectsScope({
    super.key,
    required this.repository,
    required this.workspaceId,
    required this.actor,
    this.poster = const NoOpBoardChannelPoster(),
    this.channels,
    this.onOpenChannel,
    this.pickAttachments = pickAttachmentsFromDevice,
    required super.child,
  });

  final ProjectsRepository repository;
  final String workspaceId;

  /// Current user, read at the moment of use (the session can change).
  final ProjectActor? Function() actor;

  /// Posts board status changes to a linked channel (T-020).
  final BoardChannelPoster poster;

  /// Channel list + project↔channel linking (T-021); null hides linking.
  final ChannelDirectory? channels;

  /// Opens a chat channel (T-021); null hides the shortcut.
  final void Function(String channelId)? onOpenChannel;

  /// Picks files for comment attachments (T-013); injectable for tests.
  final Future<List<PendingAttachment>> Function() pickAttachments;

  static ProjectsScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProjectsScope>();

  @override
  bool updateShouldNotify(ProjectsScope oldWidget) =>
      repository != oldWidget.repository ||
      workspaceId != oldWidget.workspaceId ||
      actor != oldWidget.actor ||
      poster != oldWidget.poster ||
      channels != oldWidget.channels ||
      onOpenChannel != oldWidget.onOpenChannel ||
      pickAttachments != oldWidget.pickAttachments;
}
