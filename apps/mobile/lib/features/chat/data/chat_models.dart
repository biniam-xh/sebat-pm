import 'package:sebatpm/data/content/rich_content.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/features/chat/data/standup.dart';

export 'package:sebatpm/data/content/rich_content.dart';
export 'package:sebatpm/features/chat/data/standup.dart';

/// Channel types from the canonical domain terms.
enum ChannelType {
  general,
  custom,
  standup;

  static ChannelType parse(String? value) => ChannelType.values.firstWhere(
    (t) => t.name == value,
    orElse: () => ChannelType.custom,
  );
}

class Channel {
  const Channel({
    required this.id,
    required this.workspaceId,
    required this.name,
    required this.type,
    this.createdBy,
    this.projectId,
    this.projectName,
    this.archived = false,
  });

  final String id;
  final String workspaceId;
  final String name;
  final ChannelType type;
  final String? createdBy;

  /// Archived channels are read-only and hidden from the list (T-027).
  final bool archived;

  /// Only custom channels can be archived; `#general` and `#standup` stay.
  bool get canArchive => type == ChannelType.custom;

  /// Linked project (T-021); [projectName] is denormalized for the header.
  final String? projectId;
  final String? projectName;
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.bodyMd,
    required this.authorId,
    this.authorName,
    this.createdAt,
    this.attachments = const [],
    this.mentionIds = const [],
    this.taskRef,
    this.boardEvent,
    this.standup,
  });

  final String id;
  final String bodyMd;
  final String authorId;

  /// Denormalized at send time so the list needs no per-message user lookup.
  final String? authorName;

  final DateTime? createdAt;

  /// Denormalized from `attachments/{id}` so the list renders without lookups.
  final List<MessageAttachment> attachments;

  /// Uids mentioned in [bodyMd] (T-023).
  final List<String> mentionIds;

  /// Task shown as a chip/card (T-019).
  final TaskRef? taskRef;

  /// Set when this is a board status post (T-020).
  final BoardEvent? boardEvent;

  /// Set when the standup bot posted this (T-015).
  final StandupPost? standup;

  /// Posted by the app (board update or standup bot), not a person.
  bool get isAppPost => boardEvent != null || standup != null;

  /// Whether [uid] may delete this message at [now] (T-024): own, not an app
  /// post, and sent less than [MessageDeletion.window] ago.
  bool canBeDeletedBy(String? uid, {DateTime? now}) {
    final sent = createdAt;
    if (uid == null || uid != authorId || isAppPost || sent == null) {
      return false;
    }
    return (now ?? DateTime.now()).difference(sent) < MessageDeletion.window;
  }
}

/// Deleting your own messages (T-024). Mirrors the time limit in
/// firestore.rules.
abstract final class MessageDeletion {
  static const window = Duration(hours: 1);
}

/// `boardEvent` on a message: a task moved between board columns (T-020).
class BoardEvent {
  const BoardEvent({
    required this.projectId,
    required this.taskId,
    this.fromStatus,
    required this.toStatus,
  });

  final String projectId;
  final String taskId;
  final TaskStatus? fromStatus;
  final TaskStatus toStatus;

  Map<String, Object?> toMap() => {
    'projectId': projectId,
    'taskId': taskId,
    'fromStatus': fromStatus?.wireName,
    'toStatus': toStatus.wireName,
  };

  static BoardEvent? fromMap(Object? map) {
    if (map is! Map) return null;
    final projectId = map['projectId'];
    final taskId = map['taskId'];
    final to = TaskStatus.tryParse(map['toStatus']);
    if (projectId is! String || taskId is! String || to == null) return null;
    return BoardEvent(
      projectId: projectId,
      taskId: taskId,
      fromStatus: TaskStatus.tryParse(map['fromStatus']),
      toStatus: to,
    );
  }
}

/// A workspace member as Chat shows them (from `users/{uid}`).
typedef ChatMember = PersonRef;

/// Who is sending, as Chat needs it (kept independent of the auth feature).
class ChatAuthor {
  const ChatAuthor({required this.uid, this.displayName});

  final String uid;
  final String? displayName;
}

/// Rejected channel creation or message send, with a user-facing message.
class ChatException implements UserMessageException {
  const ChatException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// Channel names: lowercase, hyphenated, `a-z 0-9 - _`, 1–40 chars.
abstract final class ChannelNames {
  static const maxLength = 40;

  static String normalize(String raw) {
    var name = raw.trim().toLowerCase();
    if (name.startsWith('#')) {
      name = name.substring(1);
    }
    name = name.replaceAll(RegExp(r'\s+'), '-');
    return name;
  }

  /// Returns an error message, or null when [normalized] is valid.
  static String? validate(String normalized) {
    if (normalized.isEmpty) {
      return 'Enter a channel name.';
    }
    if (normalized.length > maxLength) {
      return 'Use at most $maxLength characters.';
    }
    if (!RegExp(r'^[a-z0-9_-]+$').hasMatch(normalized)) {
      return 'Use only letters, numbers, hyphens and underscores.';
    }
    return null;
  }
}
