import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:sebatpm/core/widgets/people_scope.dart';
import 'package:sebatpm/data/content/attachment_storage.dart';
import 'package:sebatpm/data/content/rich_content.dart';
import 'package:sebatpm/data/team/active_profiles.dart';

/// Who may use the app (T-006). Access is invite-only: an admin adds an
/// email to `members/{email}`, and that Google account can then sign in, set
/// up a profile and join.
enum MemberRole {
  member('member'),
  admin('admin');

  const MemberRole(this.wireName);
  final String wireName;

  static MemberRole parse(Object? value) =>
      value == 'admin' ? MemberRole.admin : MemberRole.member;
}

enum MemberStatus {
  /// Added by an admin; has not signed in and set up a profile yet.
  invited('invited'),

  /// Signed in and joined.
  active('active');

  const MemberStatus(this.wireName);
  final String wireName;

  static MemberStatus parse(Object? value) =>
      value == 'active' ? MemberStatus.active : MemberStatus.invited;
}

/// One entry of the team list.
class TeamMember {
  const TeamMember({
    required this.email,
    required this.role,
    required this.status,
    this.uid,
  });

  final String email;
  final MemberRole role;
  final MemberStatus status;

  /// Set once they join.
  final String? uid;

  bool get isAdmin => role == MemberRole.admin;
  bool get isActive => status == MemberStatus.active;
}

/// What to do with the profile picture when saving a profile.
sealed class PhotoChange {
  const PhotoChange();
}

class KeepPhoto extends PhotoChange {
  const KeepPhoto();
}

class RemovePhoto extends PhotoChange {
  const RemovePhoto();
}

class NewPhoto extends PhotoChange {
  const NewPhoto({
    required this.bytes,
    required this.contentType,
    required this.extension,
  });

  final Uint8List bytes;
  final String contentType;
  final String extension;
}

/// A rejected team action, with a message for the user.
class TeamException implements UserMessageException {
  const TeamException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// Lowercase and trimmed, as `members` doc ids are stored.
String normalizeEmail(String email) => email.trim().toLowerCase();

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

bool isValidEmail(String email) =>
    _emailPattern.hasMatch(normalizeEmail(email));

/// Longest display name the rules accept.
const maxDisplayNameLength = 50;

/// Largest profile picture the storage rules accept.
const maxPhotoBytes = 5 * 1024 * 1024;

abstract class TeamRepository {
  /// This account's entry, or null when it was never invited (or removed).
  Stream<TeamMember?> watchMembership(String email);

  /// This account's profile, or null before it is set up.
  Stream<PersonProfile?> watchProfile(String uid);

  /// Everyone invited or active, admins first.
  Stream<List<TeamMember>> watchMembers();

  /// Profiles of active members, by uid.
  Stream<Map<String, PersonProfile>> watchPeople();

  /// Whether profile pictures can be uploaded.
  bool get supportsPhotos;

  Future<void> invite({
    required String email,
    required MemberRole role,
    required String invitedBy,
  });

  Future<void> setRole(String email, MemberRole role);

  Future<void> remove(String email);

  /// Saves the profile; with [join], also marks the invite accepted.
  Future<void> saveProfile({
    required String uid,
    required String email,
    required String displayName,
    required PhotoChange photo,
    String? currentPhotoUrl,
    bool join = false,
  });
}

class FirestoreTeamRepository implements TeamRepository {
  FirestoreTeamRepository(this._db, {this._storage});

  final FirebaseFirestore _db;
  final AttachmentStorage? _storage;

  CollectionReference<Map<String, dynamic>> get _members =>
      _db.collection('members');

  static TeamMember _memberFrom(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    final uid = data['uid'];
    return TeamMember(
      email: (data['email'] as String?) ?? doc.id,
      role: MemberRole.parse(data['role']),
      status: MemberStatus.parse(data['status']),
      uid: uid is String && uid.isNotEmpty ? uid : null,
    );
  }

  @override
  Stream<TeamMember?> watchMembership(String email) => _members
      .doc(normalizeEmail(email))
      .snapshots()
      .map((doc) => doc.exists ? _memberFrom(doc) : null);

  @override
  Stream<PersonProfile?> watchProfile(String uid) => _db
      .collection('users')
      .doc(uid)
      .snapshots()
      .map((doc) => profileFromUserDoc(uid, doc.data()));

  @override
  Stream<List<TeamMember>> watchMembers() => _members.snapshots().map((snap) {
    final list = snap.docs.map(_memberFrom).toList()
      ..sort((a, b) {
        if (a.isAdmin != b.isAdmin) return a.isAdmin ? -1 : 1;
        return a.email.compareTo(b.email);
      });
    return list;
  });

  @override
  Stream<Map<String, PersonProfile>> watchPeople() =>
      watchActiveProfiles(_db).map((list) => {for (final p in list) p.uid: p});

  @override
  bool get supportsPhotos => _storage != null;

  @override
  Future<void> invite({
    required String email,
    required MemberRole role,
    required String invitedBy,
  }) async {
    final id = normalizeEmail(email);
    if (!isValidEmail(id)) {
      throw const TeamException('Enter a valid email address.');
    }
    final ref = _members.doc(id);
    try {
      final existing = await ref.get();
      if (existing.exists) {
        throw TeamException(
          _memberFrom(existing).isActive
              ? '$id is already a member.'
              : '$id is already invited.',
        );
      }
      await ref.set({
        'email': id,
        'role': role.wireName,
        'status': MemberStatus.invited.wireName,
        'invitedBy': invitedBy,
        'invitedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (e) {
      throw TeamException("Couldn't invite $id (${e.code}).");
    }
  }

  @override
  Future<void> setRole(String email, MemberRole role) async {
    try {
      await _members.doc(normalizeEmail(email)).update({'role': role.wireName});
    } on FirebaseException catch (e) {
      throw TeamException("Couldn't change the role (${e.code}).");
    }
  }

  @override
  Future<void> remove(String email) async {
    try {
      await _members.doc(normalizeEmail(email)).delete();
    } on FirebaseException catch (e) {
      throw TeamException("Couldn't remove $email (${e.code}).");
    }
  }

  @override
  Future<void> saveProfile({
    required String uid,
    required String email,
    required String displayName,
    required PhotoChange photo,
    String? currentPhotoUrl,
    bool join = false,
  }) async {
    final name = displayName.trim();
    if (name.isEmpty) throw const TeamException('Enter your name.');
    if (name.length > maxDisplayNameLength) {
      throw const TeamException(
        'Keep your name to $maxDisplayNameLength characters.',
      );
    }

    String? photoUrl = currentPhotoUrl;
    switch (photo) {
      case KeepPhoto():
        break;
      case RemovePhoto():
        photoUrl = null;
      case NewPhoto(:final bytes, :final contentType, :final extension):
        final storage = _storage;
        if (storage == null) {
          throw const TeamException("Photos can't be uploaded here.");
        }
        if (bytes.length > maxPhotoBytes) {
          throw const TeamException('Pick a photo under 5 MB.');
        }
        try {
          photoUrl = await storage.upload(
            path:
                'users/$uid/avatar/${DateTime.now().millisecondsSinceEpoch}.$extension',
            bytes: bytes,
            contentType: contentType,
          );
        } catch (_) {
          throw const TeamException("Couldn't upload the photo. Try again.");
        }
    }

    final userRef = _db.collection('users').doc(uid);
    try {
      final existing = await userRef.get();
      final batch = _db.batch()
        ..set(userRef, {
          'displayName': name,
          'photoUrl': photoUrl,
          'email': normalizeEmail(email),
          'updatedAt': FieldValue.serverTimestamp(),
          if (!existing.exists) 'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      if (join) {
        batch.update(_members.doc(normalizeEmail(email)), {
          'status': MemberStatus.active.wireName,
          'uid': uid,
          'joinedAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    } on FirebaseException catch (e) {
      throw TeamException("Couldn't save your profile (${e.code}).");
    }
  }
}
