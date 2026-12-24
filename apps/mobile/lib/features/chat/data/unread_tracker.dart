import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';

/// Live unread counts per channel for one member (T-026).
///
/// A channel counts messages by others since the member last read it, or
/// since their read baseline if they never opened it.
class UnreadTracker extends ChangeNotifier {
  UnreadTracker(this._repository, this.uid) {
    _marksSub = _repository.watchReadMarks(uid).listen((marks) {
      _marks = marks;
      _sync();
    });
    unawaited(
      _repository.readBaseline(uid).then((b) {
        _baseline = b;
        _sync();
      }, onError: (Object _) {}),
    );
  }

  final ChatRepository _repository;
  final String uid;

  StreamSubscription<Map<String, DateTime>>? _marksSub;
  Map<String, DateTime> _marks = const {};
  DateTime? _baseline;
  List<Channel> _channels = const [];
  String? _openChannelId;
  final _subs = <String, ({DateTime since, StreamSubscription<int> sub})>{};
  final _counts = <String, int>{};
  bool _disposed = false;

  /// The channel on screen, which never counts as unread.
  String? get openChannelId => _openChannelId;

  /// Unread messages in [channelId]; the open channel always shows 0.
  int countFor(String channelId) =>
      channelId == _openChannelId ? 0 : (_counts[channelId] ?? 0);

  /// Unread messages across the listed (non-archived) channels.
  int get total => _channels
      .where((c) => !c.archived)
      .fold(0, (sum, c) => sum + countFor(c.id));

  void setChannels(List<Channel> channels) {
    _channels = channels;
    _sync();
  }

  /// Marks the open channel read up to its newest message.
  void openChannel(String? channelId, {DateTime? newestMessageAt}) {
    final changed = _openChannelId != channelId;
    _openChannelId = channelId;
    if (channelId != null && newestMessageAt != null) {
      final mark = _marks[channelId];
      if (mark == null || newestMessageAt.isAfter(mark)) {
        _marks = {..._marks, channelId: newestMessageAt};
        unawaited(
          _repository
              .markRead(uid, channelId, newestMessageAt)
              .catchError((Object _) {}),
        );
        _sync();
      }
    }
    if (changed) _notify();
  }

  void _sync() {
    final baseline = _baseline;
    if (baseline == null) return;
    final ids = {for (final c in _channels) c.id};
    for (final id in _subs.keys.where((id) => !ids.contains(id)).toList()) {
      unawaited(_subs.remove(id)!.sub.cancel());
      _counts.remove(id);
    }
    for (final c in _channels) {
      final since = _marks[c.id] ?? baseline;
      final current = _subs[c.id];
      if (current != null && current.since == since) continue;
      unawaited(current?.sub.cancel());
      _subs[c.id] = (
        since: since,
        sub: _repository
            .watchUnreadCount(c.id, since: since, myUid: uid)
            .listen((n) {
              if (_counts[c.id] == n) return;
              _counts[c.id] = n;
              _notify();
            }, onError: (Object _) {}),
      );
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_marksSub?.cancel());
    for (final s in _subs.values) {
      unawaited(s.sub.cancel());
    }
    super.dispose();
  }
}
