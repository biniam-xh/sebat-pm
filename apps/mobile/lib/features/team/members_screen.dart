import 'package:flutter/material.dart';

import 'package:sebatpm/core/widgets/people_scope.dart';
import 'package:sebatpm/core/widgets/person_avatar.dart';
import 'package:sebatpm/features/team/member_gate.dart';
import 'package:sebatpm/features/team/team_repository.dart';

/// Who is on the team (T-006). Everyone sees the list; admins invite people
/// by email, make or unmake admins, and remove people. Nobody changes or
/// removes themselves, so there is always an admin.
class MembersScreen extends StatefulWidget {
  const MembersScreen({super.key, required this.repository, required this.me});

  final TeamRepository repository;
  final MemberSession me;

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  late final Stream<List<TeamMember>> _members = widget.repository
      .watchMembers();

  void _show(String message) => ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(message)));

  Future<void> _invite() async {
    final invited = await showDialog<String>(
      context: context,
      builder: (_) => _InviteDialog(
        onInvite: (email, role) => widget.repository.invite(
          email: email,
          role: role,
          invitedBy: widget.me.uid,
        ),
      ),
    );
    if (invited != null && mounted) {
      _show('Invited $invited. Ask them to sign in with Google using it.');
    }
  }

  Future<void> _setRole(TeamMember m, MemberRole role) async {
    try {
      await widget.repository.setRole(m.email, role);
    } on TeamException catch (e) {
      _show(e.message);
    }
  }

  Future<void> _remove(TeamMember m, String label) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(m.isActive ? 'Remove $label?' : 'Cancel the invite?'),
        content: Text(
          m.isActive
              ? "They lose access right away. Their messages and tasks stay."
              : '${m.email} will no longer be able to join.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            key: const Key('confirm-remove-member'),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(m.isActive ? 'Remove' : 'Cancel invite'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.repository.remove(m.email);
    } on TeamException catch (e) {
      _show(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAdmin = widget.me.isAdmin;
    return Scaffold(
      appBar: AppBar(title: const Text('Members')),
      floatingActionButton: isAdmin
          ? FloatingActionButton.extended(
              key: const Key('invite-member'),
              onPressed: _invite,
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: const Text('Invite'),
            )
          : null,
      body: StreamBuilder<List<TeamMember>>(
        stream: _members,
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(child: Text("Couldn't load the members."));
          }
          final members = snap.data;
          if (members == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final active = members.where((m) => m.isActive).toList();
          final invited = members.where((m) => !m.isActive).toList();
          Widget header(String text) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              text,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          );
          return ListView(
            padding: const EdgeInsets.only(bottom: 88),
            children: [
              header('Members (${active.length})'),
              for (final m in active) _tile(m, isAdmin),
              if (invited.isNotEmpty) ...[
                header('Invited (${invited.length})'),
                for (final m in invited) _tile(m, isAdmin),
              ],
              if (isAdmin)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Invited people sign in with Google using that email, '
                    'then choose a name and photo.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _tile(TeamMember m, bool isAdmin) {
    final profile = m.uid == null
        ? null
        : PeopleScope.profileOf(context, m.uid!);
    final isMe = m.email == normalizeEmail(widget.me.email);
    final name = isMe ? widget.me.displayName : profile?.displayName ?? m.email;
    final label = isMe ? '$name (you)' : name;
    final details = [
      if (name != m.email) m.email,
      if (m.isAdmin) 'Admin',
      if (!m.isActive) 'Invited',
    ].join(' · ');
    return ListTile(
      key: ValueKey('member-${m.email}'),
      leading: PersonAvatar(
        uid: m.uid ?? m.email,
        name: name,
        photoUrl: isMe ? widget.me.photoUrl : null,
      ),
      title: Text(label, overflow: TextOverflow.ellipsis),
      subtitle: details.isEmpty ? null : Text(details),
      trailing: isAdmin && !isMe
          ? PopupMenuButton<String>(
              key: ValueKey('member-menu-${m.email}'),
              tooltip: 'Member options',
              onSelected: (action) => switch (action) {
                'admin' => _setRole(m, MemberRole.admin),
                'member' => _setRole(m, MemberRole.member),
                _ => _remove(m, name),
              },
              itemBuilder: (_) => [
                if (m.isAdmin)
                  const PopupMenuItem(
                    value: 'member',
                    child: Text('Remove admin'),
                  )
                else
                  const PopupMenuItem(
                    value: 'admin',
                    child: Text('Make admin'),
                  ),
                PopupMenuItem(
                  value: 'remove',
                  child: Text(
                    m.isActive ? 'Remove from team' : 'Cancel invite',
                  ),
                ),
              ],
            )
          : null,
    );
  }
}

class _InviteDialog extends StatefulWidget {
  const _InviteDialog({required this.onInvite});

  final Future<void> Function(String email, MemberRole role) onInvite;

  @override
  State<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<_InviteDialog> {
  final _email = TextEditingController();
  bool _admin = false;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = normalizeEmail(_email.text);
    if (!isValidEmail(email)) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.onInvite(
        email,
        _admin ? MemberRole.admin : MemberRole.member,
      );
      if (mounted) Navigator.of(context).pop(email);
    } on TeamException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Invite someone'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('invite-email'),
            controller: _email,
            autofocus: true,
            enabled: !_sending,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Their Google email',
              errorText: _error,
            ),
            onSubmitted: (_) => _send(),
          ),
          CheckboxListTile(
            key: const Key('invite-admin'),
            contentPadding: EdgeInsets.zero,
            value: _admin,
            onChanged: _sending
                ? null
                : (v) => setState(() => _admin = v ?? false),
            title: const Text('Make them an admin'),
            controlAffinity: ListTileControlAffinity.leading,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('invite-send'),
          onPressed: _sending ? null : _send,
          child: const Text('Invite'),
        ),
      ],
    );
  }
}
