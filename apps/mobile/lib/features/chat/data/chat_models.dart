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
  });

  final String id;
  final String bodyMd;
  final String authorId;

  /// Denormalized at send time so the list needs no per-message user lookup.
  final String? authorName;

  final DateTime? createdAt;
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
