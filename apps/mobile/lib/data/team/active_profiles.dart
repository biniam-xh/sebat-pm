import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:sebatpm/core/widgets/people_scope.dart';

/// A `users/{uid}` doc as a profile, or null before a name is set.
PersonProfile? profileFromUserDoc(String uid, Map<String, dynamic>? data) {
  final name = (data?['displayName'] as String?)?.trim();
  if (name == null || name.isEmpty) return null;
  final photo = data?['photoUrl'];
  return PersonProfile(
    uid: uid,
    displayName: name,
    photoUrl: photo is String && photo.isNotEmpty ? photo : null,
  );
}

/// Profiles of active members only (T-006), sorted by name. People who
/// signed in without an invite, or were removed, have a `users` doc but are
/// left out. Shared by Chat and Projects member lists.
Stream<List<PersonProfile>> watchActiveProfiles(FirebaseFirestore db) {
  final active = db
      .collection('members')
      .where('status', isEqualTo: 'active')
      .snapshots()
      .map(
        (snap) => {
          for (final d in snap.docs)
            if (d.data()['uid'] is String) d.data()['uid'] as String,
        },
      );
  final users = db.collection('users').snapshots();
  return _combineLatest(active, users, (uids, snap) {
    final list =
        <PersonProfile>[
          for (final d in snap.docs)
            if (uids.contains(d.id)) ?profileFromUserDoc(d.id, d.data()),
        ]..sort(
          (a, b) => a.displayName.toLowerCase().compareTo(
            b.displayName.toLowerCase(),
          ),
        );
    return list;
  });
}

/// Emits [combine] of both streams' latest values once each has emitted.
/// Every listener gets its own subscriptions, like Firestore snapshots, so
/// widgets that rebuild can listen again.
Stream<R> _combineLatest<A, B, R>(
  Stream<A> a,
  Stream<B> b,
  R Function(A, B) combine,
) => Stream<R>.multi((controller) {
  A? lastA;
  B? lastB;
  var hasA = false;
  var hasB = false;
  void emit() {
    if (hasA && hasB) controller.add(combine(lastA as A, lastB as B));
  }

  final subA = a.listen((v) {
    lastA = v;
    hasA = true;
    emit();
  }, onError: controller.addError);
  final subB = b.listen((v) {
    lastB = v;
    hasB = true;
    emit();
  }, onError: controller.addError);
  controller.onCancel = () async {
    await subA.cancel();
    await subB.cancel();
  };
});
