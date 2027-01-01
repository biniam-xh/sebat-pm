import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/app/app.dart';
import 'package:sebatpm/data/content/attachment_storage.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';
import 'package:sebatpm/features/team/member_gate.dart';
import 'package:sebatpm/features/team/members_screen.dart';
import 'package:sebatpm/features/team/profile_screen.dart';
import 'package:sebatpm/features/team/team_repository.dart';

import 'fake_auth_repository.dart';
import 'support/team_seed.dart';

/// A valid 1×1 PNG, so the preview decodes.
const onePixelPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

class FakePhotoStorage implements AttachmentStorage {
  final uploads = <String, String>{}; // path -> contentType

  @override
  Future<String> upload({
    required String path,
    required Uint8List bytes,
    required String contentType,
  }) async {
    uploads[path] = contentType;
    return 'https://files.example/$path';
  }
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> invite(
  FakeFirebaseFirestore db,
  String email, {
  String role = 'member',
}) => db.doc('members/$email').set({
  'email': email,
  'role': role,
  'status': 'invited',
  'invitedBy': 'admin',
});

void main() {
  group('T-006: invite-only access', () {
    late FakeFirebaseFirestore db;

    setUp(() => db = FakeFirebaseFirestore());

    testWidgets('an account nobody invited sees no team data', (tester) async {
      final auth = FakeAuthRepository.signedIn();
      addTearDown(auth.dispose);

      await tester.pumpWidget(SebatPmApp(authRepository: auth, firestore: db));
      await settle(tester);

      expect(find.text("You don't have access yet"), findsOneWidget);
      expect(find.textContaining('tester@example.com'), findsOneWidget);
      expect(find.text('#general'), findsNothing);
      // Nothing is set up for a stranger.
      expect((await db.collection('channels').get()).docs, isEmpty);

      await tester.tap(find.byKey(const Key('no-access-sign-out')));
      await settle(tester);
      expect(auth.signOutCalls, 1);
      expect(find.text('Continue with Google'), findsOneWidget);
    });

    testWidgets('an invited person sets up a profile and joins', (
      tester,
    ) async {
      await invite(db, 'tester@example.com');
      final auth = FakeAuthRepository.signedIn();
      addTearDown(auth.dispose);

      await tester.pumpWidget(SebatPmApp(authRepository: auth, firestore: db));
      await settle(tester);

      expect(find.text('Set up your profile'), findsOneWidget);
      expect(find.text('#general'), findsNothing);
      // Prefilled with the Google name, which they can change.
      final field = find.byKey(const Key('profile-name'));
      expect(tester.widget<TextField>(field).controller!.text, 'Tester');

      await tester.enterText(field, '');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('profile-save')))
            .onPressed,
        isNull,
        reason: 'a name is required',
      );

      await tester.enterText(field, '  Tess  ');
      await tester.pump();
      await tester.tap(find.byKey(const Key('profile-save')));
      await settle(tester);

      final member = (await db.doc('members/tester@example.com').get()).data()!;
      expect(member['status'], 'active');
      expect(member['uid'], 'test-uid');
      expect(member['role'], 'member');
      final profile = (await db.doc('users/test-uid').get()).data()!;
      expect(profile['displayName'], 'Tess');
      expect(profile['photoUrl'], isNull);

      expect(find.text('#general'), findsWidgets);
    });

    testWidgets('an existing member goes straight in', (tester) async {
      await seedTester(db);
      final auth = FakeAuthRepository.signedIn();
      addTearDown(auth.dispose);

      await tester.pumpWidget(SebatPmApp(authRepository: auth, firestore: db));
      await settle(tester);

      expect(find.text('Set up your profile'), findsNothing);
      expect(find.text('#general'), findsWidgets);
    });

    testWidgets('removing a member locks them out at once', (tester) async {
      await seedTester(db);
      final auth = FakeAuthRepository.signedIn();
      addTearDown(auth.dispose);

      await tester.pumpWidget(SebatPmApp(authRepository: auth, firestore: db));
      await settle(tester);
      expect(find.text('#general'), findsWidgets);

      await db.doc('members/tester@example.com').delete();
      await settle(tester);

      expect(find.text("You don't have access yet"), findsOneWidget);
      expect(find.text('#general'), findsNothing);
    });

    testWidgets('invite emails are matched without regard to case', (
      tester,
    ) async {
      await invite(db, 'tester@example.com');
      final auth = FakeAuthRepository.signedIn(email: 'Tester@Example.com');
      addTearDown(auth.dispose);

      await tester.pumpWidget(SebatPmApp(authRepository: auth, firestore: db));
      await settle(tester);

      expect(find.text('Set up your profile'), findsOneWidget);
    });
  });

  group('T-006: profile', () {
    late FakeFirebaseFirestore db;
    late FakePhotoStorage storage;
    late FirestoreTeamRepository repo;

    setUp(() {
      db = FakeFirebaseFirestore();
      storage = FakePhotoStorage();
      repo = FirestoreTeamRepository(db, storage: storage);
    });

    testWidgets('edit the name and add a photo from settings', (tester) async {
      await seedTester(db);
      final photo = NewPhoto(
        bytes: base64Decode(onePixelPng),
        contentType: 'image/png',
        extension: 'png',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(
            uid: 'test-uid',
            email: 'tester@example.com',
            repository: repo,
            initialName: 'Tester',
            pickPhoto: () async => photo,
          ),
        ),
      );

      expect(find.text('Edit profile'), findsOneWidget);
      expect(find.byKey(const Key('profile-remove-photo')), findsNothing);
      await tester.tap(find.byKey(const Key('profile-choose-photo')));
      await tester.pump();
      expect(find.byKey(const Key('profile-remove-photo')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('profile-name')), 'Tess');
      await tester.tap(find.byKey(const Key('profile-save')));
      await settle(tester);

      expect(storage.uploads.length, 1);
      final path = storage.uploads.keys.single;
      expect(path, startsWith('users/test-uid/avatar/'));
      expect(path, endsWith('.png'));
      final profile = (await db.doc('users/test-uid').get()).data()!;
      expect(profile['displayName'], 'Tess');
      expect(profile['photoUrl'], 'https://files.example/$path');
      // Editing does not touch the membership.
      final member = (await db.doc('members/tester@example.com').get()).data()!;
      expect(member['status'], 'active');
    });

    test('removing the photo clears it', () async {
      await seedTester(
        db,
        profile: {'photoUrl': 'https://files.example/old.png'},
      );
      await repo.saveProfile(
        uid: 'test-uid',
        email: 'tester@example.com',
        displayName: 'Tester',
        photo: const RemovePhoto(),
        currentPhotoUrl: 'https://files.example/old.png',
      );
      expect(
        (await db.doc('users/test-uid').get()).data()!['photoUrl'],
        isNull,
      );
    });

    test('names must be 1 to 50 characters', () async {
      expect(
        () => repo.saveProfile(
          uid: 'u',
          email: 'u@example.com',
          displayName: '   ',
          photo: const KeepPhoto(),
        ),
        throwsA(isA<TeamException>()),
      );
      expect(
        () => repo.saveProfile(
          uid: 'u',
          email: 'u@example.com',
          displayName: 'x' * 51,
          photo: const KeepPhoto(),
        ),
        throwsA(isA<TeamException>()),
      );
    });

    test('photos over 5 MB are refused', () async {
      expect(
        () => repo.saveProfile(
          uid: 'u',
          email: 'u@example.com',
          displayName: 'U',
          photo: NewPhoto(
            bytes: Uint8List(maxPhotoBytes + 1),
            contentType: 'image/png',
            extension: 'png',
          ),
        ),
        throwsA(isA<TeamException>()),
      );
      expect(storage.uploads, isEmpty);
    });
  });

  group('T-006: members', () {
    late FakeFirebaseFirestore db;
    late FirestoreTeamRepository repo;

    setUp(() {
      db = FakeFirebaseFirestore();
      repo = FirestoreTeamRepository(db);
    });

    const admin = MemberSession(
      uid: 'test-uid',
      email: 'tester@example.com',
      displayName: 'Tester',
      isAdmin: true,
    );

    Future<void> pumpMembers(WidgetTester tester, MemberSession me) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MembersScreen(repository: repo, me: me),
        ),
      );
      await settle(tester);
    }

    testWidgets('an admin invites someone by email', (tester) async {
      await seedTester(db, role: 'admin');
      await pumpMembers(tester, admin);

      await tester.tap(find.byKey(const Key('invite-member')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('invite-email')), 'nope');
      await tester.tap(find.byKey(const Key('invite-send')));
      await tester.pump();
      expect(find.text('Enter a valid email address.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('invite-email')),
        ' Ann@Example.com ',
      );
      await tester.tap(find.byKey(const Key('invite-send')));
      await settle(tester);

      final doc = (await db.doc('members/ann@example.com').get()).data()!;
      expect(doc['status'], 'invited');
      expect(doc['role'], 'member');
      expect(doc['invitedBy'], 'test-uid');
      expect(find.textContaining('Invited ann@example.com'), findsWidgets);
      expect(find.text('Invited (1)'), findsOneWidget);
    });

    test('inviting someone twice is refused', () async {
      await invite(db, 'ann@example.com');
      expect(
        () => repo.invite(
          email: 'ANN@example.com',
          role: MemberRole.member,
          invitedBy: 'test-uid',
        ),
        throwsA(isA<TeamException>()),
      );
    });

    testWidgets('an admin makes someone admin and removes them', (
      tester,
    ) async {
      await seedTester(db, role: 'admin');
      await seedMember(db, uid: 'bob', name: 'Bob', email: 'bob@example.com');
      await pumpMembers(tester, admin);

      // Nobody gets a menu for themselves, so an admin always remains.
      expect(
        find.byKey(const ValueKey('member-menu-tester@example.com')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey('member-menu-bob@example.com')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make admin'));
      await settle(tester);
      expect(
        (await db.doc('members/bob@example.com').get()).data()!['role'],
        'admin',
      );

      await tester.tap(
        find.byKey(const ValueKey('member-menu-bob@example.com')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from team'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-remove-member')));
      await settle(tester);
      expect((await db.doc('members/bob@example.com').get()).exists, isFalse);
    });

    testWidgets('members who are not admins only see the list', (tester) async {
      await seedTester(db);
      await seedMember(db, uid: 'bob', name: 'Bob', email: 'bob@example.com');
      await pumpMembers(
        tester,
        const MemberSession(
          uid: 'test-uid',
          email: 'tester@example.com',
          displayName: 'Tester',
        ),
      );

      expect(find.text('Members (2)'), findsOneWidget);
      expect(find.byKey(const Key('invite-member')), findsNothing);
      expect(
        find.byKey(const ValueKey('member-menu-bob@example.com')),
        findsNothing,
      );
    });

    test('chat only lists active members', () async {
      await seedMember(db, uid: 'ann', name: 'Ann');
      // Signed in once without an invite: a profile but no membership.
      await db.doc('users/stranger').set({'displayName': 'Stranger'});
      // Invited, not joined yet.
      await db.doc('users/cara').set({'displayName': 'Cara'});
      await invite(db, 'cara@example.com');

      final members = await FirestoreChatRepository(db).watchMembers().first;
      expect(members.map((m) => m.uid), ['ann']);
    });
  });
}
