import 'package:flutter/material.dart';

import 'package:sebatpm/core/widgets/people_scope.dart';
import 'package:sebatpm/features/auth/auth_user.dart';
import 'package:sebatpm/features/team/profile_screen.dart';
import 'package:sebatpm/features/team/team_repository.dart';

/// The signed-in member as the app shows them (T-006): their chosen name
/// and photo, not the Google ones.
class MemberSession {
  const MemberSession({
    required this.uid,
    required this.email,
    required this.displayName,
    this.photoUrl,
    this.isAdmin = false,
  });

  final String uid;
  final String email;
  final String displayName;
  final String? photoUrl;
  final bool isAdmin;

  @override
  bool operator ==(Object other) =>
      other is MemberSession &&
      other.uid == uid &&
      other.email == email &&
      other.displayName == displayName &&
      other.photoUrl == photoUrl &&
      other.isAdmin == isAdmin;

  @override
  int get hashCode => Object.hash(uid, email, displayName, photoUrl, isAdmin);
}

/// Gives every screen the member session and the team repository.
class MemberScope extends InheritedWidget {
  const MemberScope({
    super.key,
    required this.repository,
    required this.session,
    required super.child,
  });

  final TeamRepository repository;

  /// Null until the signed-in account has joined.
  final MemberSession? session;

  static MemberScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MemberScope>();

  @override
  bool updateShouldNotify(MemberScope oldWidget) =>
      repository != oldWidget.repository || session != oldWidget.session;
}

/// Lets a signed-in account in only when an admin invited its email
/// (T-006). Invited people set up their profile first; anyone else sees
/// [NoAccessScreen].
class MemberGate extends StatefulWidget {
  const MemberGate({
    super.key,
    required this.user,
    required this.repository,
    required this.onSignOut,
    required this.child,
    this.onSession,
  });

  final AuthUser user;
  final TeamRepository repository;
  final Future<void> Function() onSignOut;
  final Widget child;

  /// Called with the session once the member is in, and with null when
  /// they lose access.
  final ValueChanged<MemberSession?>? onSession;

  @override
  State<MemberGate> createState() => _MemberGateState();
}

class _MemberGateState extends State<MemberGate> {
  late Stream<TeamMember?> _membership;
  late Stream<PersonProfile?> _profile;
  MemberSession? _reported;
  bool _hasReported = false;

  @override
  void initState() {
    super.initState();
    _watch();
  }

  @override
  void didUpdateWidget(MemberGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.uid != widget.user.uid ||
        oldWidget.user.email != widget.user.email ||
        oldWidget.repository != widget.repository) {
      _watch();
    }
  }

  void _watch() {
    final email = widget.user.email ?? '';
    _membership = widget.repository.watchMembership(email);
    _profile = widget.repository.watchProfile(widget.user.uid);
  }

  @override
  void dispose() {
    if (_reported != null) {
      final onSession = widget.onSession;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => onSession?.call(null),
      );
    }
    super.dispose();
  }

  /// Reports session changes after the frame, never during build.
  void _report(MemberSession? session) {
    if (_hasReported && session == _reported) return;
    _hasReported = true;
    _reported = session;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _reported == session) widget.onSession?.call(session);
    });
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.user.email;
    if (email == null || email.isEmpty) {
      _report(null);
      return NoAccessScreen(email: null, onSignOut: widget.onSignOut);
    }
    return StreamBuilder<TeamMember?>(
      stream: _membership,
      builder: (context, memberSnap) {
        if (memberSnap.hasError) {
          _report(null);
          return NoAccessScreen(email: email, onSignOut: widget.onSignOut);
        }
        if (!memberSnap.hasData &&
            memberSnap.connectionState == ConnectionState.waiting) {
          return const _Loading();
        }
        final member = memberSnap.data;
        if (member == null) {
          _report(null);
          return NoAccessScreen(email: email, onSignOut: widget.onSignOut);
        }
        return StreamBuilder<PersonProfile?>(
          stream: _profile,
          builder: (context, profileSnap) {
            if (!profileSnap.hasData &&
                profileSnap.connectionState == ConnectionState.waiting) {
              return const _Loading();
            }
            final profile = profileSnap.data;
            if (!member.isActive || profile == null) {
              _report(null);
              return ProfileScreen(
                uid: widget.user.uid,
                email: email,
                repository: widget.repository,
                initialName: profile?.displayName ?? widget.user.displayName,
                initialPhotoUrl: profile?.photoUrl,
                join: !member.isActive,
                setup: true,
                onSignOut: widget.onSignOut,
              );
            }
            _report(
              MemberSession(
                uid: widget.user.uid,
                email: email,
                displayName: profile.displayName,
                photoUrl: profile.photoUrl,
                isAdmin: member.isAdmin,
              ),
            );
            return widget.child;
          },
        );
      },
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

/// Shown to a Google account that nobody invited (or that was removed).
class NoAccessScreen extends StatelessWidget {
  const NoAccessScreen({
    super.key,
    required this.email,
    required this.onSignOut,
  });

  final String? email;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 48,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  "You don't have access yet",
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  email == null
                      ? 'SebatPM is invite-only. Sign in with the Google '
                            'account an admin invited.'
                      : 'SebatPM is invite-only. Ask an admin to invite '
                            '$email, or sign in with the account they invited.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton.tonal(
                  key: const Key('no-access-sign-out'),
                  onPressed: onSignOut,
                  child: const Text('Use another account'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
