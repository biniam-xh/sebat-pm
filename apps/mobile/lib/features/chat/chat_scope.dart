import 'package:flutter/widgets.dart';

import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';

/// Provides Chat its repository and active workspace.
///
/// The app builds this from Firestore, so Chat never reaches for a global
/// Firebase instance (tests inject a repository backed by a fake Firestore).
class ChatScope extends InheritedWidget {
  const ChatScope({
    super.key,
    required this.repository,
    required this.workspaceId,
    this.openChannelRequests,
    this.visibleChannel,
    this.onOpenTask,
    this.onOpenProject,
    required super.child,
  });

  final ChatRepository repository;
  final String workspaceId;

  /// Set to a channel id to open it (e.g. from a notification tap, T-023).
  final ValueNotifier<String?>? openChannelRequests;

  /// Chat keeps this set to the channel on screen (null when none), so the
  /// app can skip notifications for it (T-028).
  final ValueNotifier<String?>? visibleChannel;

  /// Opens a task from a chat chip (T-019). The app wires this to Projects,
  /// so Chat never imports PM widgets; null hides the "Open task" action.
  final void Function(TaskRef task)? onOpenTask;

  /// Opens a channel's linked project (T-021); null hides the shortcut.
  final void Function(String projectId)? onOpenProject;

  static ChatScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChatScope>();

  @override
  bool updateShouldNotify(ChatScope oldWidget) =>
      repository != oldWidget.repository ||
      workspaceId != oldWidget.workspaceId ||
      openChannelRequests != oldWidget.openChannelRequests ||
      visibleChannel != oldWidget.visibleChannel ||
      onOpenTask != oldWidget.onOpenTask ||
      onOpenProject != oldWidget.onOpenProject;
}
