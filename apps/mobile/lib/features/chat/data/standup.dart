/// Standup bot (T-015): config the team edits, and the bot's posts.
///
/// The bot itself runs server-side (functions/src/standup.ts, `standupTick`):
/// at [StandupConfig.time] on [StandupConfig.days] it posts one dated kickoff
/// in `#standup` that pings everyone, then after
/// [StandupConfig.followUpMinutes] tags whoever has not posted yet.
library;

/// Author id of the bot's messages (matches `BOT_UID` in the function).
const standupBotUid = 'standup-bot';

/// `standupConfig/{workspaceId}`.
class StandupConfig {
  const StandupConfig({
    this.enabled = false,
    this.hour = 9,
    this.minute = 30,
    required this.timeZone,
    this.days = weekdays,
    this.followUpMinutes = defaultFollowUpMinutes,
  });

  /// ISO weekdays, 1 = Monday … 7 = Sunday (same as [DateTime.weekday]).
  static const weekdays = [1, 2, 3, 4, 5];
  static const defaultFollowUpMinutes = 15;
  static const followUpChoices = [5, 10, 15, 30, 60];

  final bool enabled;
  final int hour;
  final int minute;

  /// IANA zone the time is in, e.g. `America/Chicago`.
  final String timeZone;
  final List<int> days;
  final int followUpMinutes;

  /// `HH:mm`, as stored.
  String get time =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  StandupConfig copyWith({
    bool? enabled,
    int? hour,
    int? minute,
    String? timeZone,
    List<int>? days,
    int? followUpMinutes,
  }) => StandupConfig(
    enabled: enabled ?? this.enabled,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    timeZone: timeZone ?? this.timeZone,
    days: days ?? this.days,
    followUpMinutes: followUpMinutes ?? this.followUpMinutes,
  );

  Map<String, Object?> toMap() => {
    'enabled': enabled,
    'time': time,
    'timeZone': timeZone,
    'days': ([...days.toSet()]..sort()),
    'followUpMinutes': followUpMinutes,
  };

  /// Null when [map] is missing or malformed.
  static StandupConfig? fromMap(Map<String, dynamic>? map) {
    if (map == null) return null;
    final match = RegExp(
      r'^([01]\d|2[0-3]):([0-5]\d)$',
    ).firstMatch(map['time'] as String? ?? '');
    final zone = map['timeZone'];
    if (match == null || zone is! String || zone.isEmpty) return null;
    final followUp = map['followUpMinutes'];
    return StandupConfig(
      enabled: map['enabled'] == true,
      hour: int.parse(match[1]!),
      minute: int.parse(match[2]!),
      timeZone: zone,
      days: [
        for (final d in (map['days'] as List?) ?? const [])
          if (d is int && d >= 1 && d <= 7) d,
      ],
      followUpMinutes: followUp is int ? followUp : defaultFollowUpMinutes,
    );
  }
}

enum StandupPostKind { kickoff, followup }

/// `standup` on a bot message.
class StandupPost {
  const StandupPost({
    required this.runId,
    required this.kind,
    required this.date,
    required this.dateLabel,
  });

  final String runId;
  final StandupPostKind kind;

  /// `YYYY-MM-DD` in the team's zone.
  final String date;

  /// e.g. "Thursday, 24 December 2026".
  final String dateLabel;

  static StandupPost? fromMap(Object? map) {
    if (map is! Map) return null;
    final runId = map['runId'];
    final date = map['date'];
    if (runId is! String || date is! String) return null;
    final label = map['dateLabel'];
    return StandupPost(
      runId: runId,
      kind: map['kind'] == 'followup'
          ? StandupPostKind.followup
          : StandupPostKind.kickoff,
      date: date,
      dateLabel: label is String && label.isNotEmpty ? label : date,
    );
  }
}
