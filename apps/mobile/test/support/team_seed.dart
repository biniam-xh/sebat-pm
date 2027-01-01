import 'package:cloud_firestore/cloud_firestore.dart';

/// Adds an active team member (T-006): a profile plus a `members` entry, as
/// if they accepted an invite. Member lists only show active members.
Future<void> seedMember(
  FirebaseFirestore db, {
  required String uid,
  required String name,
  String? email,
  String role = 'member',
  Map<String, Object?> profile = const {},
}) async {
  final address = (email ?? '$uid@example.com').toLowerCase();
  await db.doc('users/$uid').set({'displayName': name, ...profile});
  await db.doc('members/$address').set({
    'email': address,
    'role': role,
    'status': 'active',
    'uid': uid,
  });
}

/// The account [FakeAuthRepository.signedIn] uses, as an active member.
Future<void> seedTester(
  FirebaseFirestore db, {
  String uid = 'test-uid',
  String email = 'tester@example.com',
  String role = 'member',
  Map<String, Object?> profile = const {},
}) => seedMember(
  db,
  uid: uid,
  name: 'Tester',
  email: email,
  role: role,
  profile: profile,
);
