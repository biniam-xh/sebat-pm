import 'dart:typed_data';

import 'package:sebatpm/data/integration/task_ref.dart';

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
  });

  final String id;
  final String workspaceId;
  final String name;
  final ChannelType type;
  final String? createdBy;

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
class ChatMember {
  const ChatMember({required this.uid, required this.displayName});

  final String uid;
  final String displayName;
}

/// Mention encoding (T-023). In markdown a mention is `[@Name](mention:uid)`
/// so it renders as a highlighted link and still reads well as plain text;
/// `mentionIds` carries the uids for notifications. Mirrored by
/// functions/src/mentions.ts.
abstract final class MentionText {
  static const scheme = 'mention';
  static const maxMentions = 20;

  /// Converts composer text, where picked members appear as `@Name`, into
  /// markdown plus the uids still present in the text.
  static ({String bodyMd, List<String> mentionIds}) encode(
    String text,
    Map<String, String> pickedNamesByUid,
  ) {
    if (pickedNamesByUid.isEmpty) return (bodyMd: text, mentionIds: const []);
    // One pass, longest names first, so "@Ann Lee" wins over "@Ann" and an
    // already-encoded mention is never matched again.
    final picks = pickedNamesByUid.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));
    final uidByName = {for (final p in picks) p.value: p.key};
    final pattern = RegExp(
      '@(${picks.map((p) => RegExp.escape(p.value)).join('|')})'
      r'(?![\p{L}\p{N}_])',
      unicode: true,
    );
    final ids = <String>[];
    final body = text.replaceAllMapped(pattern, (m) {
      final name = m[1]!;
      final uid = uidByName[name]!;
      if (!ids.contains(uid)) {
        if (ids.length >= maxMentions) return m[0]!;
        ids.add(uid);
      }
      final label = name.replaceAll(RegExp(r'[\[\]()]'), '');
      return '[@$label]($scheme:$uid)';
    });
    return (bodyMd: body, mentionIds: ids);
  }

  /// The active `@query` ending at [cursor], or null when not mentioning.
  /// A query may contain one space (first + last name) but not a newline.
  static String? activeQuery(String text, int cursor) {
    if (cursor < 0 || cursor > text.length) return null;
    final before = text.substring(0, cursor);
    final at = before.lastIndexOf('@');
    if (at < 0) return null;
    if (at > 0 && !RegExp(r'\s').hasMatch(before[at - 1])) return null;
    final query = before.substring(at + 1);
    if (query.contains('\n') || query.length > 30) return null;
    if (' '.allMatches(query).length > 1) return null;
    return query;
  }

  static List<ChatMember> suggestions(
    List<ChatMember> members,
    String query, {
    String? excludeUid,
    int limit = 5,
  }) {
    final q = query.toLowerCase();
    final matches =
        members
            .where((m) => m.uid != excludeUid)
            .where((m) => m.displayName.toLowerCase().contains(q))
            .toList()
          ..sort((a, b) {
            final aStarts = a.displayName.toLowerCase().startsWith(q) ? 0 : 1;
            final bStarts = b.displayName.toLowerCase().startsWith(q) ? 0 : 1;
            if (aStarts != bStarts) return aStarts - bStarts;
            return a.displayName.compareTo(b.displayName);
          });
    return matches.take(limit).toList();
  }
}

/// A file already uploaded and attached to a message (T-022).
class MessageAttachment {
  const MessageAttachment({
    required this.id,
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    required this.storagePath,
    required this.downloadUrl,
  });

  final String id;
  final String name;
  final String mimeType;
  final int sizeBytes;
  final String storagePath;
  final String downloadUrl;

  bool get isImage => AttachmentRules.isImage(mimeType);

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'mimeType': mimeType,
    'sizeBytes': sizeBytes,
    'storagePath': storagePath,
    'downloadUrl': downloadUrl,
  };

  static MessageAttachment? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final url = raw['downloadUrl'];
    if (url is! String || url.isEmpty) return null;
    return MessageAttachment(
      id: raw['id'] as String? ?? '',
      name: raw['name'] as String? ?? 'file',
      mimeType: raw['mimeType'] as String? ?? 'application/octet-stream',
      sizeBytes: (raw['sizeBytes'] as num?)?.toInt() ?? 0,
      storagePath: raw['storagePath'] as String? ?? '',
      downloadUrl: url,
    );
  }
}

/// A picked file waiting to be sent with the next message.
class PendingAttachment {
  const PendingAttachment({
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    required this.readBytes,
  });

  final String name;
  final String mimeType;
  final int sizeBytes;
  final Future<Uint8List> Function() readBytes;
}

/// Attachment limits shared by the client checks and mirrored in
/// `storage.rules` / `firestore.rules` (architecture §5).
abstract final class AttachmentRules {
  static const maxBytes = 10 * 1024 * 1024;
  static const maxPerMessage = 5;

  static const _imageTypes = {
    'image/png',
    'image/jpeg',
    'image/gif',
    'image/webp',
    'image/heic',
    'image/heif',
    'image/bmp',
  };

  static const _documentTypes = {
    'application/pdf',
    'text/plain',
    'text/csv',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.ms-powerpoint',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'application/zip',
  };

  static bool isImage(String mimeType) => _imageTypes.contains(mimeType);

  static bool isAllowedType(String mimeType) =>
      _imageTypes.contains(mimeType) || _documentTypes.contains(mimeType);

  /// Returns a user-facing error, or null when the file may be attached.
  static String? validate({
    required String name,
    required String mimeType,
    required int sizeBytes,
  }) {
    if (!isAllowedType(mimeType)) {
      return '$name: this file type is not supported.';
    }
    if (sizeBytes > maxBytes) {
      return '$name is larger than 10 MB.';
    }
    if (sizeBytes <= 0) {
      return '$name is empty.';
    }
    return null;
  }

  static String formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Storage-safe file name segment.
  static String safeFileName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    if (cleaned.isEmpty) return 'file';
    return cleaned.length > 100
        ? cleaned.substring(cleaned.length - 100)
        : cleaned;
  }
}

/// Who is sending, as Chat needs it (kept independent of the auth feature).
class ChatAuthor {
  const ChatAuthor({required this.uid, this.displayName});

  final String uid;
  final String? displayName;
}

/// Rejected channel creation or message send, with a user-facing message.
class ChatException implements Exception {
  const ChatException(this.message);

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
