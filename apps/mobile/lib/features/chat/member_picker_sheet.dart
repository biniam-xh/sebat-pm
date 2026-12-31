import 'package:flutter/material.dart';

import 'package:sebatpm/core/widgets/person_avatar.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';

/// Bottom sheet listing the other members, to start a direct message
/// (T-029). Pops with the chosen [ChatMember].
class MemberPickerSheet extends StatefulWidget {
  const MemberPickerSheet({
    super.key,
    required this.members,
    required this.myUid,
  });

  final Stream<List<ChatMember>> members;
  final String myUid;

  @override
  State<MemberPickerSheet> createState() => _MemberPickerSheetState();
}

class _MemberPickerSheetState extends State<MemberPickerSheet> {
  late final Stream<List<ChatMember>> _members = widget.members;
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  'New direct message',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  key: const ValueKey('dm-search'),
                  decoration: const InputDecoration(
                    hintText: 'Search people',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: StreamBuilder<List<ChatMember>>(
                  stream: _members,
                  builder: (context, snap) {
                    if (!snap.hasData) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    final q = _query.toLowerCase();
                    final people = [
                      for (final m in snap.data!)
                        if (m.uid != widget.myUid &&
                            (q.isEmpty ||
                                m.displayName.toLowerCase().contains(q)))
                          m,
                    ];
                    if (people.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          q.isEmpty
                              ? 'Nobody else has joined yet.'
                              : 'No one matches "$_query".',
                          textAlign: TextAlign.center,
                        ),
                      );
                    }
                    return ListView(
                      shrinkWrap: true,
                      children: [
                        for (final m in people)
                          ListTile(
                            key: ValueKey('dm-member-${m.uid}'),
                            leading: PersonAvatar(
                              uid: m.uid,
                              name: m.displayName,
                            ),
                            title: Text(m.displayName),
                            onTap: () => Navigator.of(context).pop(m),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
