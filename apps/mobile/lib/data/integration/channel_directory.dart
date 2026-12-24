import 'package:sebatpm/data/integration/channel_ref.dart';

/// Channel list and project↔channel linking for PM (T-021).
///
/// PM uses this instead of Chat code; both sides' references are written
/// together so `projects.channelId` and `channels.projectId` stay consistent.
abstract interface class ChannelDirectory {
  Stream<List<ChannelRef>> watchChannels(String workspaceId);

  /// Links [projectId] to [channel], first clearing any link either side had.
  Future<void> link({
    required String projectId,
    required String projectName,
    required ChannelRef channel,
  });

  /// Clears the project's link and the channel's back-reference.
  Future<void> unlink({required String projectId});
}
