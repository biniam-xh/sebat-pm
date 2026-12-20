import 'package:flutter/widgets.dart';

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
    required super.child,
  });

  final ChatRepository repository;
  final String workspaceId;

  static ChatScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChatScope>();

  @override
  bool updateShouldNotify(ChatScope oldWidget) =>
      repository != oldWidget.repository ||
      workspaceId != oldWidget.workspaceId;
}
