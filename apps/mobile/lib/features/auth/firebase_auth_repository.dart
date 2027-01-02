import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'package:sebatpm/features/auth/auth_repository.dart';
import 'package:sebatpm/features/auth/auth_user.dart';
import 'package:sebatpm/firebase/google_sign_in_config.dart';

/// Firebase Auth + Google Sign-In implementation.
///
/// Uses `google_sign_in` 6.x (account-picker flow). Credential Manager in 7.x
/// often returns "No credentials available" on Android emulators.
class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({FirebaseAuth? auth, GoogleSignIn? googleSignIn})
    : _auth = auth ?? FirebaseAuth.instance,
      _googleSignIn =
          googleSignIn ??
          GoogleSignIn(
            scopes: const ['email', 'profile'],
            serverClientId: kGoogleServerClientId,
          );

  final FirebaseAuth _auth;
  final GoogleSignIn _googleSignIn;

  @override
  Stream<AuthUser?> authStateChanges() {
    return _auth.authStateChanges().map(_mapUser);
  }

  @override
  AuthUser? get currentUser => _mapUser(_auth.currentUser);

  @override
  Future<void> signInWithGoogle() async {
    if (kIsWeb) {
      // A full-page redirect, not a popup: popups don't come back to a web
      // app opened from an iPhone's Home Screen (T-031). The app is served
      // from the auth domain, so the sign-in stays on one site.
      await _auth.signInWithRedirect(GoogleAuthProvider());
      return;
    }

    final googleUser = await _googleSignIn.signIn();
    if (googleUser == null) {
      // User dismissed the account picker.
      return;
    }

    final googleAuth = await googleUser.authentication;
    final idToken = googleAuth.idToken;
    if (idToken == null) {
      throw StateError(
        'Google Sign-In did not return an idToken. '
        'Confirm the Web client ID (serverClientId) matches Firebase.',
      );
    }

    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: idToken,
    );
    // The profile (`users/{uid}`) is set up by the member after an admin
    // invites them (T-006), not copied from Google on every sign-in.
    await _auth.signInWithCredential(credential);
  }

  @override
  Future<void> signOut() async {
    if (!kIsWeb) {
      try {
        await _googleSignIn.signOut();
      } catch (_) {
        // Still clear Firebase session if Google sign-out fails.
      }
    }
    await _auth.signOut();
  }

  static AuthUser? _mapUser(User? user) {
    if (user == null) {
      return null;
    }
    return AuthUser(
      uid: user.uid,
      email: user.email,
      displayName: user.displayName,
      photoUrl: user.photoURL,
    );
  }
}
