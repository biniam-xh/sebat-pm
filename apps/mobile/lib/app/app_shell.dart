import 'package:flutter/material.dart';

import 'package:sebatpm/app/app_mode.dart';
import 'package:sebatpm/features/auth/auth_scope.dart';
import 'package:sebatpm/features/chat/chat_home_screen.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/notifications/notifications_scope.dart';
import 'package:sebatpm/features/projects/projects_home_screen.dart';
import 'package:sebatpm/features/settings/settings_screen.dart';
import 'package:sebatpm/features/team/member_gate.dart';

/// Dual-mode shell: Chat (default) | Projects.
///
/// Chat and Projects screens must not import each other — only this shell
/// composes them.
class AppShell extends StatefulWidget {
  const AppShell({super.key, this.initialMode = AppMode.chat});

  final AppMode initialMode;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late AppMode _mode;
  ValueNotifier<String?>? _openRequests;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final requests = ChatScope.maybeOf(context)?.openChannelRequests;
    if (requests != _openRequests) {
      _openRequests?.removeListener(_onOpenRequest);
      _openRequests = requests?..addListener(_onOpenRequest);
      // Cold start from a notification: show Chat on the first frame.
      if (requests?.value != null) _mode = AppMode.chat;
    }
  }

  @override
  void dispose() {
    _openRequests?.removeListener(_onOpenRequest);
    super.dispose();
  }

  /// A notification tap opens a channel: make sure Chat is showing.
  void _onOpenRequest() {
    if (_openRequests?.value != null && _mode != AppMode.chat) {
      setState(() => _mode = AppMode.chat);
    }
  }

  /// Signs out from Settings: closes the pages above the shell first, so the
  /// sign-in screen is what shows afterwards.
  Future<void> _signOut() async {
    final auth = AuthScope.maybeOf(context);
    if (auth == null) {
      return;
    }
    final push = NotificationsScope.maybeOf(context);
    Navigator.of(context).popUntil((route) => route.isFirst);
    // Unregister while still signed in, so the token write is allowed.
    await push?.unregister();
    await auth.signOut();
  }

  /// Maps the auth session to Chat's author type, keeping Chat auth-agnostic.
  ChatAuthor? _chatAuthor() {
    final user = AuthScope.maybeOf(context)?.currentUser;
    if (user == null) {
      return null;
    }
    // The name the member chose (T-006), else the Google one.
    final session = MemberScope.maybeOf(context)?.session;
    return ChatAuthor(
      uid: user.uid,
      displayName: session?.displayName ?? user.displayName ?? user.email,
    );
  }

  /// Opens the member's settings (T-028).
  void _openSettings() {
    final prefs = SettingsScope.maybeOf(context)?.notificationPrefs;
    final user = AuthScope.maybeOf(context)?.currentUser;
    if (prefs == null || user == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          uid: user.uid,
          repository: prefs,
          displayName:
              MemberScope.maybeOf(context)?.session?.displayName ??
              user.displayName,
          email: user.email,
          onSignOut: _signOut,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canOpenSettings =
        SettingsScope.maybeOf(context) != null &&
        AuthScope.maybeOf(context)?.currentUser != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('SebatPM'),
        actions: [
          if (canOpenSettings)
            IconButton(
              tooltip: 'Settings',
              onPressed: _openSettings,
              icon: const Icon(Icons.settings_outlined),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(52),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SegmentedButton<AppMode>(
              segments: const [
                ButtonSegment<AppMode>(
                  value: AppMode.chat,
                  label: Text('Chat'),
                  icon: Icon(Icons.chat_bubble_outline, size: 18),
                ),
                ButtonSegment<AppMode>(
                  value: AppMode.projects,
                  label: Text('Projects'),
                  icon: Icon(Icons.view_kanban_outlined, size: 18),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (next) {
                setState(() => _mode = next.single);
              },
            ),
          ),
        ),
      ),
      body: switch (_mode) {
        AppMode.chat => ChatHomeScreen(author: _chatAuthor()),
        AppMode.projects => const ProjectsHomeScreen(),
      },
    );
  }
}
