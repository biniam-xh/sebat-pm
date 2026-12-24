import 'dart:typed_data';

/// Rich content shared by chat messages and task comments: mentions and
/// attachments. Lives outside both features so neither imports the other.

/// An error whose [message] is written for the user and can be shown as-is.
abstract interface class UserMessageException implements Exception {
  String get message;
}

/// A person who can be mentioned (from `users/{uid}`).
class PersonRef {
  const PersonRef({required this.uid, required this.displayName});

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

  static List<PersonRef> suggestions(
    List<PersonRef> members,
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

/// A file already uploaded and attached to a message or comment (T-022,
/// T-013).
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

/// A picked file waiting to be sent with the next message or comment.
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

  /// User-facing text for a Firebase Storage error [code].
  static String uploadError(String fileName, String code) => switch (code) {
    'unauthorized' || 'unauthenticated' =>
      'Upload of $fileName was refused. Check the file type and size.',
    'retry-limit-exceeded' || 'canceled' =>
      'Upload of $fileName failed. Check your connection and try again.',
    'quota-exceeded' => 'Storage is full. Ask an admin to free up space.',
    _ => "Couldn't upload $fileName ($code). Try again.",
  };

  /// Storage-safe file name segment.
  static String safeFileName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    if (cleaned.isEmpty) return 'file';
    return cleaned.length > 100
        ? cleaned.substring(cleaned.length - 100)
        : cleaned;
  }
}
