import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:sebatpm/data/integration/board_channel_poster.dart';
import 'package:sebatpm/data/integration/channel_directory.dart';
import 'package:sebatpm/data/integration/channel_ref.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';

/// Chat's side of the PM ↔ Chat contracts. Chat owns channels and the message
/// schema, so these implementations live here; PM only sees the interfaces.
class FirestoreChannelDirectory implements ChannelDirectory {
  FirestoreChannelDirectory(this._db, this._chat);

  final FirebaseFirestore _db;
  final ChatRepository _chat;

  @override
  Stream<List<ChannelRef>> watchChannels(String workspaceId) => _chat
      .watchChannels(workspaceId)
      .map(
        (channels) => [
          for (final c in channels) ChannelRef(channelId: c.id, name: c.name),
        ],
      );

  @override
  Future<void> link({
    required String projectId,
    required String projectName,
    required ChannelRef channel,
  }) {
    final projectRef = _db.collection('projects').doc(projectId);
    final channelRef = _db.collection('channels').doc(channel.channelId);
    return _db.runTransaction((tx) async {
      final project = await tx.get(projectRef);
      final target = await tx.get(channelRef);
      if (!project.exists) throw StateError('Project not found');
      if (!target.exists) throw StateError('Channel not found');

      // Reads first, then writes (transaction rule).
      final oldChannelId = project.data()?['channelId'] as String?;
      final oldProjectId = target.data()?['projectId'] as String?;

      if (oldChannelId != null && oldChannelId != channel.channelId) {
        tx.update(_db.collection('channels').doc(oldChannelId), {
          'projectId': FieldValue.delete(),
          'projectName': FieldValue.delete(),
        });
      }
      if (oldProjectId != null && oldProjectId != projectId) {
        tx.update(_db.collection('projects').doc(oldProjectId), {
          'channelId': FieldValue.delete(),
          'channelName': FieldValue.delete(),
        });
      }
      tx.update(projectRef, {
        'channelId': channel.channelId,
        'channelName': channel.name,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      tx.update(channelRef, {
        'projectId': projectId,
        'projectName': projectName,
      });
    });
  }

  @override
  Future<void> unlink({required String projectId}) {
    final projectRef = _db.collection('projects').doc(projectId);
    return _db.runTransaction((tx) async {
      final project = await tx.get(projectRef);
      final channelId = project.data()?['channelId'] as String?;
      if (channelId == null) return;
      final channelRef = _db.collection('channels').doc(channelId);
      final channel = await tx.get(channelRef);
      if (channel.exists && channel.data()?['projectId'] == projectId) {
        tx.update(channelRef, {
          'projectId': FieldValue.delete(),
          'projectName': FieldValue.delete(),
        });
      }
      tx.update(projectRef, {
        'channelId': FieldValue.delete(),
        'channelName': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }
}

/// Writes board status changes as channel messages (T-020).
class FirestoreBoardChannelPoster implements BoardChannelPoster {
  FirestoreBoardChannelPoster(this._db);

  final FirebaseFirestore _db;

  /// Plain-text fallback, so the post reads well anywhere markdown renders.
  static String bodyFor(
    String actorName,
    TaskRef task,
    TaskStatus from,
    TaskStatus to,
  ) =>
      '$actorName moved **${_escape(task.title)}** '
      'from ${from.label} to ${to.label}.';

  static String _escape(String s) =>
      s.replaceAllMapped(RegExp(r'([\\`*_\[\]#])'), (m) => '\\${m[1]}');

  @override
  Future<void> postStatusChange({
    required String channelId,
    required TaskRef task,
    required TaskStatus fromStatus,
    required TaskStatus toStatus,
    required String actorUid,
    required String actorName,
  }) async {
    // Archived channels are read-only (T-027): skip the post quietly.
    final channel = await _db.collection('channels').doc(channelId).get();
    if (channel.data()?['archived'] == true) return;
    final body = bodyFor(actorName, task, fromStatus, toStatus);
    await _db.collection('channels').doc(channelId).collection('messages').add({
      'bodyMd': body.length > 4000 ? body.substring(0, 4000) : body,
      'authorId': actorUid,
      'authorName': actorName,
      'attachmentIds': const <String>[],
      'attachments': const <Object>[],
      'mentionIds': const <String>[],
      'taskRef': task.toMap(),
      'boardEvent': BoardEvent(
        projectId: task.projectId,
        taskId: task.taskId,
        fromStatus: fromStatus,
        toStatus: toStatus,
      ).toMap(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}
