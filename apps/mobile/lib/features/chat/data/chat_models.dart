import 'dart:typed_data';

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
  });

  final String id;
  final String workspaceId;
  final String name;
  final ChannelType type;
  final String? createdBy;
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.bodyMd,
    required this.authorId,
    this.authorName,
    this.createdAt,
    this.attachments = const [],
  });

  final String id;
  final String bodyMd;
  final String authorId;

  /// Denormalized at send time so the list needs no per-message user lookup.
  final String? authorName;

  final DateTime? createdAt;

  /// Denormalized from `attachments/{id}` so the list renders without lookups.
  final List<MessageAttachment> attachments;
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
    return cleaned.length > 100 ? cleaned.substring(cleaned.length - 100) : cleaned;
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
