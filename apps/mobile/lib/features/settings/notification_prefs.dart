import 'package:cloud_firestore/cloud_firestore.dart';

/// Which chat messages push a notification to a member (T-028). Stored as
/// `users/{uid}.notifyLevel`; the `onMessageMention` function reads it.
enum NotificationLevel {
  /// Every new message in any channel (the default).
  all('all'),

  /// Only messages that tag the member, plus bot posts (standup, board).
  mentions('mentions');

  const NotificationLevel(this.wire);

  final String wire;

  /// Anything unknown or unset means the default, [all].
  static NotificationLevel parse(Object? value) =>
      value == mentions.wire ? mentions : all;
}

/// Reads and saves a member's notification preference.
abstract class NotificationPrefsRepository {
  Stream<NotificationLevel> watchLevel(String uid);

  /// Throws [NotificationPrefsException] when the save is refused.
  Future<void> saveLevel(String uid, NotificationLevel level);
}

class NotificationPrefsException implements Exception {
  const NotificationPrefsException(this.message);

  final String message;

  @override
  String toString() => message;
}

class FirestoreNotificationPrefsRepository
    implements NotificationPrefsRepository {
  FirestoreNotificationPrefsRepository(this._db);

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _user(String uid) =>
      _db.collection('users').doc(uid);

  @override
  Stream<NotificationLevel> watchLevel(String uid) => _user(
    uid,
  ).snapshots().map((s) => NotificationLevel.parse(s.data()?['notifyLevel']));

  @override
  Future<void> saveLevel(String uid, NotificationLevel level) async {
    try {
      await _user(
        uid,
      ).set({'notifyLevel': level.wire}, SetOptions(merge: true));
    } on FirebaseException catch (e) {
      throw NotificationPrefsException(
        e.code == 'permission-denied'
            ? 'You can only change your own settings.'
            : 'Could not save your notification setting.',
      );
    }
  }
}
