import 'package:flutter/material.dart';

import 'package:sebatpm/core/widgets/person_avatar.dart';
import 'package:sebatpm/features/notifications/notifications_scope.dart';
import 'package:sebatpm/features/notifications/push_registrar.dart';
import 'package:sebatpm/features/settings/notification_prefs.dart';
import 'package:sebatpm/features/team/member_gate.dart';
import 'package:sebatpm/features/team/members_screen.dart';
import 'package:sebatpm/features/team/profile_screen.dart';

/// Gives the shell the settings repository (T-028).
class SettingsScope extends InheritedWidget {
  const SettingsScope({
    super.key,
    required this.notificationPrefs,
    required super.child,
  });

  final NotificationPrefsRepository notificationPrefs;

  static SettingsScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsScope>();

  @override
  bool updateShouldNotify(SettingsScope oldWidget) =>
      notificationPrefs != oldWidget.notificationPrefs;
}

/// The member's settings page: their profile and the team (T-006), and
/// which messages notify them (T-028).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.uid,
    required this.repository,
    this.displayName,
    this.email,
    this.onSignOut,
  });

  final String uid;
  final NotificationPrefsRepository repository;
  final String? displayName;
  final String? email;

  /// Signs the member out; the Sign out row shows only when this is set.
  final Future<void> Function()? onSignOut;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final Stream<NotificationLevel> _level = widget.repository.watchLevel(
    widget.uid,
  );

  /// Shown at once while the save is in flight.
  NotificationLevel? _pending;

  Future<void> _choose(NotificationLevel level) async {
    setState(() => _pending = level);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await widget.repository.saveLevel(widget.uid, level);
    } on NotificationPrefsException catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  Future<void> _confirmSignOut() async {
    final signOut = widget.onSignOut;
    if (signOut == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'This phone stops getting notifications until you sign in again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-sign-out'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (ok == true) await signOut();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scope = MemberScope.maybeOf(context);
    final session = scope?.session;
    final name = widget.displayName?.trim();
    final email = widget.email?.trim();
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        top: false,
        child: ListView(
          children: [
            if (scope != null && session != null) ...[
              ListTile(
                key: const Key('settings-profile'),
                leading: PersonAvatar(
                  uid: session.uid,
                  name: session.displayName,
                  photoUrl: session.photoUrl ?? '',
                  radius: 24,
                ),
                title: Text(session.displayName),
                subtitle: Text(
                  session.isAdmin ? '${session.email} · Admin' : session.email,
                ),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ProfileScreen(
                      uid: session.uid,
                      email: session.email,
                      repository: scope.repository,
                      initialName: session.displayName,
                      initialPhotoUrl: session.photoUrl,
                    ),
                  ),
                ),
              ),
              ListTile(
                key: const Key('settings-members'),
                leading: const Icon(Icons.group_outlined),
                title: const Text('Members'),
                subtitle: Text(
                  session.isAdmin
                      ? 'Invite people and manage the team'
                      : 'Who is on the team',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => MembersScreen(
                      repository: scope.repository,
                      me: session,
                    ),
                  ),
                ),
              ),
            ] else if ((name?.isNotEmpty ?? false) ||
                (email?.isNotEmpty ?? false))
              ListTile(
                leading: const Icon(Icons.account_circle_outlined),
                title: Text(name?.isNotEmpty == true ? name! : email!),
                subtitle: name?.isNotEmpty == true && email != null
                    ? Text(email)
                    : null,
              ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                'Notifications',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            const _DevicePushTile(),
            StreamBuilder<NotificationLevel>(
              stream: _level,
              builder: (context, snap) {
                final current = _pending ?? snap.data ?? NotificationLevel.all;
                return RadioGroup<NotificationLevel>(
                  groupValue: current,
                  onChanged: (v) {
                    if (v != null && v != current) _choose(v);
                  },
                  child: const Column(
                    children: [
                      RadioListTile<NotificationLevel>(
                        key: Key('notify-all'),
                        value: NotificationLevel.all,
                        title: Text('All messages'),
                        subtitle: Text(
                          'Every new message in any channel, plus direct '
                          'messages.',
                        ),
                      ),
                      RadioListTile<NotificationLevel>(
                        key: Key('notify-mentions'),
                        value: NotificationLevel.mentions,
                        title: Text('Tags and bots only'),
                        subtitle: Text(
                          'Only direct messages, tags, and standup and '
                          'board updates.',
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            if (widget.onSignOut != null) ...[
              const Divider(),
              ListTile(
                key: const Key('settings-sign-out'),
                leading: Icon(Icons.logout, color: theme.colorScheme.error),
                title: Text(
                  'Sign out',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                onTap: _confirmSignOut,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Whether this device gets pushes, and a button to turn them on, for the
/// web app (T-031). The phone app asks by itself, so it shows nothing.
class _DevicePushTile extends StatefulWidget {
  const _DevicePushTile();

  @override
  State<_DevicePushTile> createState() => _DevicePushTileState();
}

class _DevicePushTileState extends State<_DevicePushTile> {
  PushRegistrar? _registrar;
  DevicePush? _status;
  var _asking = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final registrar = NotificationsScope.maybeOf(context);
    if (registrar != _registrar) {
      _registrar = registrar;
      _load();
    }
  }

  Future<void> _load() async {
    final registrar = _registrar;
    if (registrar == null) return;
    try {
      final status = await registrar.status();
      if (mounted) setState(() => _status = status);
    } catch (error) {
      debugPrint('Push status failed: $error');
    }
  }

  Future<void> _enable() async {
    final registrar = _registrar;
    if (registrar == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _asking = true);
    try {
      final status = await registrar.enable();
      if (mounted) setState(() => _status = status);
    } catch (error) {
      debugPrint('Turning on pushes failed: $error');
      messenger?.showSnackBar(
        const SnackBar(content: Text('Could not turn on notifications.')),
      );
    } finally {
      if (mounted) setState(() => _asking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (status == null || status == DevicePush.automatic) {
      return const SizedBox.shrink();
    }
    final (icon, title, subtitle) = switch (status) {
      DevicePush.on => (
        Icons.notifications_active_outlined,
        'On for this device',
        'New messages show up here as notifications.',
      ),
      DevicePush.needsPermission => (
        Icons.notifications_none,
        'Off for this device',
        'Turn them on to hear about new messages.',
      ),
      DevicePush.blocked => (
        Icons.notifications_off_outlined,
        'Blocked for this device',
        'Allow notifications for SebatPM in your browser or phone settings.',
      ),
      _ => (
        Icons.notifications_off_outlined,
        'Not available in this browser',
        'On iPhone: tap Share, then Add to Home Screen, and open SebatPM '
            'from your Home Screen.',
      ),
    };
    return ListTile(
      key: const Key('device-push'),
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: status == DevicePush.needsPermission
          ? FilledButton(
              key: const Key('device-push-enable'),
              onPressed: _asking ? null : _enable,
              child: const Text('Turn on'),
            )
          : null,
    );
  }
}
