import 'package:sebatpm/data/integration/task_ref.dart';

/// PM calls this contract; Chat owns the message write schema (T-020).
abstract interface class BoardChannelPoster {
  Future<void> postStatusChange({
    required String channelId,
    required TaskRef task,
    required TaskStatus fromStatus,
    required TaskStatus toStatus,
    required String actorUid,
    required String actorName,
  });
}

/// No-op poster for shell / tests.
class NoOpBoardChannelPoster implements BoardChannelPoster {
  const NoOpBoardChannelPoster();

  @override
  Future<void> postStatusChange({
    required String channelId,
    required TaskRef task,
    required TaskStatus fromStatus,
    required TaskStatus toStatus,
    required String actorUid,
    required String actorName,
  }) async {}
}
