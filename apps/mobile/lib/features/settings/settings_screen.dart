import 'package:flutter/material.dart';

import 'package:sebatpm/features/settings/notification_prefs.dart';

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

/// The member's settings page (T-028): account details and which messages
/// notify them.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.uid,
    required this.repository,
    this.displayName,
    this.email,
  });

  final String uid;
  final NotificationPrefsRepository repository;
  final String? displayName;
  final String? email;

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = widget.displayName?.trim();
    final email = widget.email?.trim();
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        top: false,
        child: ListView(
          children: [
            if ((name?.isNotEmpty ?? false) || (email?.isNotEmpty ?? false))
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
            StreamBuilder<NotificationLevel>(
              stream: _level,
              builder: (context, snap) {
                final current =
                    _pending ?? snap.data ?? NotificationLevel.all;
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
          ],
        ),
      ),
    );
  }
}
