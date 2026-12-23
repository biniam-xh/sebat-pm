import 'dart:async';

import 'package:flutter/material.dart';

import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/auth/auth_repository.dart';
import 'package:sebatpm/features/auth/auth_user.dart';
import 'package:sebatpm/features/auth/sign_in_screen.dart';
import 'package:sebatpm/features/notifications/push_registrar.dart';

/// Gates the dual-mode shell behind a Firebase Auth session.
class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.authRepository,
    required this.child,
    this.bootstrap = const TeamBootstrap(),
    this.push,
  });

  final AuthRepository authRepository;
  final Widget child;

  /// Default-workspace bootstrap run once per signed-in session.
  final TeamBootstrap bootstrap;

  /// Registers this device for pushes after sign-in (null in tests).
  final PushRegistrar? push;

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

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthUser?>(
      stream: widget.authRepository.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          final existing = widget.authRepository.currentUser;
          if (existing != null) {
            unawaited(_ensureWorkspaceBootstrapped(existing));
            return widget.child;
          }
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final user = snapshot.data;
        if (user == null) {
          _workspaceBootstrapped = false;
          return SignInScreen(authRepository: widget.authRepository);
        }

        unawaited(_ensureWorkspaceBootstrapped(user));
        return widget.child;
      },
    );
  }
}
