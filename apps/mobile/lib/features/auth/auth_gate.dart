import 'dart:async';

import 'package:flutter/material.dart';

import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/auth/auth_repository.dart';
import 'package:sebatpm/features/auth/auth_user.dart';
import 'package:sebatpm/features/auth/sign_in_screen.dart';
import 'package:sebatpm/features/notifications/push_registrar.dart';
import 'package:sebatpm/features/team/member_gate.dart';
import 'package:sebatpm/features/team/team_repository.dart';

/// Gates the dual-mode shell behind a Firebase Auth session and, with a
/// [team] repository, behind an invite (T-006).
class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.authRepository,
    required this.child,
    this.bootstrap = const TeamBootstrap(),
    this.push,
    this.team,
    this.onSession,
  });

  final AuthRepository authRepository;
  final Widget child;

  /// Default-workspace bootstrap run once per signed-in session.
  final TeamBootstrap bootstrap;

  /// Registers this device for pushes after sign-in (null in tests).
  final PushRegistrar? push;

  /// Invite-only access (T-006); null lets every signed-in account in
  /// (tests without Firestore).
  final TeamRepository? team;

  /// The member session once the account has joined; null otherwise.
  final ValueChanged<MemberSession?>? onSession;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _workspaceBootstrapped = false;

  Future<void> _ensureWorkspaceBootstrapped(AuthUser user) async {
    if (_workspaceBootstrapped) {
      return;
    }

    _workspaceBootstrapped = true;
    try {
      await widget.bootstrap.ensureReady();
    } catch (error) {
      // Preserve the auth flow even if bootstrap fails; the app can retry.
      debugPrint('Workspace bootstrap failed: $error');
      _workspaceBootstrapped = false;
    }
    try {
      await widget.push?.register(user.uid);
    } catch (error) {
      debugPrint('Push registration failed: $error');
    }
  }

  Future<void> _signOut() async {
    // Unregister while still signed in, so the token write is allowed.
    await widget.push?.unregister();
    await widget.authRepository.signOut();
  }

  /// The shell, behind the invite check when there is one. The workspace
  /// is set up and pushes registered only once the account is a member.
  Widget _signedIn(AuthUser user) {
    final team = widget.team;
    if (team == null) {
      unawaited(_ensureWorkspaceBootstrapped(user));
      return widget.child;
    }
    return MemberGate(
      key: ValueKey(user.uid),
      user: user,
      repository: team,
      onSignOut: _signOut,
      onSession: (session) {
        if (session != null) unawaited(_ensureWorkspaceBootstrapped(user));
        widget.onSession?.call(session);
      },
      child: widget.child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthUser?>(
      stream: widget.authRepository.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          final existing = widget.authRepository.currentUser;
          if (existing != null) return _signedIn(existing);
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final user = snapshot.data;
        if (user == null) {
          _workspaceBootstrapped = false;
          return SignInScreen(authRepository: widget.authRepository);
        }

        return _signedIn(user);
      },
    );
  }
}
