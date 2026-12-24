import 'package:cloud_firestore/cloud_firestore.dart';

/// Default workspace bootstrap for Track S / T-005.
///
/// The product supports multiple workspaces in the model, but the MVP bootstrap
/// path always creates one default workspace named "Sebat" and ensures the
/// default channels `#general` and the standup bot's `#standup` (T-015) exist
/// for it.
class TeamBootstrap {
  const TeamBootstrap({this.teamId = defaultTeamId, this.firestore});

  static const defaultTeamId = 'default';
  static const defaultWorkspaceName = 'Sebat';
  static const generalChannelName = 'general';
  static const standupChannelName = 'standup';

  /// Channel doc ids are workspace-scoped so two workspaces can each own a
  /// `#general` (and so a channel name is unique within its workspace).
  static String channelIdFor(String workspaceId, String channelName) =>
      '${workspaceId}_$channelName';

  final String teamId;
  final FirebaseFirestore? firestore;

  /// Idempotent: creates the workspace, `#general` and `#standup` only when
  /// missing, in one transaction so concurrent first sign-ins cannot overwrite
  /// each other.
  Future<TeamBootstrapResult> ensureReady() async {
    final db = firestore ?? FirebaseFirestore.instance;
    final workspaceRef = db.collection('workspaces').doc(teamId);
    final generalId = channelIdFor(teamId, generalChannelName);
    final generalRef = db.collection('channels').doc(generalId);
    final standupId = channelIdFor(teamId, standupChannelName);
    final standupRef = db.collection('channels').doc(standupId);

    final outcome = await db.runTransaction((tx) async {
      final workspace = await tx.get(workspaceRef);
      final general = await tx.get(generalRef);
      final standup = await tx.get(standupRef);
      var seeded = false;

      if (!workspace.exists) {
        tx.set(workspaceRef, {
          'name': defaultWorkspaceName,
          'timezone': 'UTC',
          'createdAt': FieldValue.serverTimestamp(),
        });
        seeded = true;
      }

      if (!general.exists) {
        tx.set(generalRef, {
          'workspaceId': teamId,
          'name': generalChannelName,
          'type': 'general',
          'createdBy': 'system',
          'createdAt': FieldValue.serverTimestamp(),
        });
        seeded = true;
      }

      if (!standup.exists) {
        tx.set(standupRef, {
          'workspaceId': teamId,
          'name': standupChannelName,
          'type': 'standup',
          'createdBy': 'system',
          'createdAt': FieldValue.serverTimestamp(),
        });
        seeded = true;
      }

      final name = workspace.data()?['name'] as String?;
      return (seeded: seeded, workspaceName: name ?? defaultWorkspaceName);
    });

    return TeamBootstrapResult(
      teamId: teamId,
      workspaceName: outcome.workspaceName,
      generalChannelId: generalId,
      standupChannelId: standupId,
      seeded: outcome.seeded,
    );
  }
}

class TeamBootstrapResult {
  const TeamBootstrapResult({
    required this.teamId,
    required this.workspaceName,
    required this.generalChannelId,
    required this.standupChannelId,
    required this.seeded,
  });

  final String teamId;
  final String workspaceName;
  final String generalChannelId;
  final String standupChannelId;

  /// True when this call created the default workspace or a default channel.
  final bool seeded;
}
