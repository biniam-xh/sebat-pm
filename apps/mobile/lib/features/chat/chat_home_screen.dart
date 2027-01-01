import 'dart:async';

import 'package:flutter/material.dart';

import 'package:sebatpm/core/widgets/people_scope.dart';
import 'package:sebatpm/core/widgets/person_avatar.dart';
import 'package:sebatpm/core/widgets/rich_composer.dart';
import 'package:sebatpm/core/widgets/rich_views.dart';
import 'package:sebatpm/core/widgets/task_status_style.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/attachment_storage.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';
import 'package:sebatpm/features/chat/data/unread_tracker.dart';
import 'package:sebatpm/features/chat/member_picker_sheet.dart';
import 'package:sebatpm/features/chat/standup_settings_sheet.dart';

/// Chat mode: realtime channels (T-014) and messages + composer (T-018).
///
/// Must not import `features/projects`.
class ChatHomeScreen extends StatefulWidget {
  const ChatHomeScreen({
    super.key,
    this.author,
    this.pickAttachments = pickAttachmentsFromDevice,
    this.localTimeZone = deviceTimeZone,
  });

  /// Signed-in sender; null disables creating channels and sending.
  final ChatAuthor? author;

  /// Opens a file picker; injectable for tests.
  final Future<List<PendingAttachment>> Function() pickAttachments;

  /// The phone's IANA time zone for standup settings; injectable for tests.
  final Future<String> Function() localTimeZone;

  @override
  State<ChatHomeScreen> createState() => _ChatHomeScreenState();
}

class _ChatHomeScreenState extends State<ChatHomeScreen> {
  ChatRepository? _repository;
  String? _workspaceId;
  Stream<List<Channel>>? _channels;
  String? _selectedChannelId;
  bool _sidebarOpen = false;
  bool _showArchived = false;
  ValueNotifier<String?>? _openRequests;

  /// The app's "channel on screen" (T-028); cleared when Chat goes away.
  ValueNotifier<String?>? _visibleChannel;

  /// Unread counts (T-026); null when signed out.
  UnreadTracker? _unread;
  StreamSubscription<List<Channel>>? _unreadChannelsSub;

  void _startUnread() {
    _stopUnread();
    final repository = _repository;
    final workspaceId = _workspaceId;
    final uid = widget.author?.uid;
    if (repository == null || workspaceId == null || uid == null) return;
    final tracker = UnreadTracker(repository, uid)..addListener(_onUnread);
    _unread = tracker;
    _unreadChannelsSub = repository
        .watchChannels(workspaceId, memberUid: uid)
        .listen(tracker.setChannels, onError: (Object _) {});
  }

  void _stopUnread() {
    unawaited(_unreadChannelsSub?.cancel());
    _unreadChannelsSub = null;
    _unread?.removeListener(_onUnread);
    _unread?.dispose();
    _unread = null;
  }

  void _onUnread() {
    if (mounted) setState(() {});
  }

  /// Keeps the tracker told which channel is on screen.
  void _syncOpenChannel(String? channelId) {
    _visibleChannel = ChatScope.maybeOf(context)?.visibleChannel;
    if (_visibleChannel?.value != channelId) {
      final visible = _visibleChannel;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) visible?.value = channelId;
      });
    }
    final tracker = _unread;
    if (tracker == null || tracker.openChannelId == channelId) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_unread == tracker) tracker.openChannel(channelId);
    });
  }

  void _onSeen(String channelId, DateTime newest) {
    final tracker = _unread;
    if (tracker == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_unread == tracker && _selectedChannelId == channelId) {
        tracker.openChannel(channelId, newestMessageAt: newest);
      }
    });
  }

  Future<void> _setArchived(Channel channel, bool archived) async {
    final repository = _repository;
    if (repository == null) return;
    if (archived) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('Archive #${channel.name}?'),
          content: const Text(
            'It will be hidden from the channel list and become read-only. '
            'You can restore it from "Show archived".',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: const Text('Archive'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await repository.setChannelArchived(channel.id, archived);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            archived
                ? '#${channel.name} archived.'
                : '#${channel.name} restored.',
          ),
        ),
      );
    } on ChatException catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _onOpenRequest() {
    final id = _openRequests?.value;
    if (id == null) return;
    setState(() => _selectedChannelId = id);
    _openRequests?.value = null;
  }

  @override
  void dispose() {
    _openRequests?.removeListener(_onOpenRequest);
    _visibleChannel?.value = null;
    _stopUnread();
    super.dispose();
  }

  @override
  void didUpdateWidget(ChatHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.author?.uid != widget.author?.uid) {
      final repository = _repository;
      final workspaceId = _workspaceId;
      if (repository != null && workspaceId != null) {
        _channels = repository.watchChannels(
          workspaceId,
          memberUid: widget.author?.uid,
        );
      }
      _startUnread();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = ChatScope.maybeOf(context);
    if (scope?.openChannelRequests != _openRequests) {
      _openRequests?.removeListener(_onOpenRequest);
      _openRequests = scope?.openChannelRequests;
      _openRequests?.addListener(_onOpenRequest);
    }
    if (scope == null) {
      _repository = null;
      _channels = null;
      _stopUnread();
      return;
    }
    if (scope.repository != _repository || scope.workspaceId != _workspaceId) {
      _repository = scope.repository;
      _workspaceId = scope.workspaceId;
      _channels = scope.repository.watchChannels(
        scope.workspaceId,
        memberUid: widget.author?.uid,
      );
      _selectedChannelId = TeamBootstrap.channelIdFor(
        scope.workspaceId,
        TeamBootstrap.generalChannelName,
      );
      _startUnread();
    }
    // A request may have arrived before this screen existed (cold start).
    if (_openRequests?.value != null) {
      _selectedChannelId = _openRequests!.value;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openRequests?.value = null;
      });
    }
  }

  Future<void> _createChannel() async {
    final repository = _repository;
    final author = widget.author;
    final workspaceId = _workspaceId;
    if (repository == null || author == null || workspaceId == null) {
      return;
    }
    final created = await showDialog<Channel>(
      context: context,
      builder: (_) => _CreateChannelDialog(
        onCreate: (rawName) => repository.createChannel(
          workspaceId: workspaceId,
          rawName: rawName,
          author: author,
        ),
      ),
    );
    if (created != null && mounted) {
      setState(() {
        _selectedChannelId = created.id;
        _sidebarOpen = false;
      });
    }
  }

  /// Picks a member and opens (or starts) a direct message (T-029).
  Future<void> _startDirectMessage() async {
    final repository = _repository;
    final author = widget.author;
    final workspaceId = _workspaceId;
    if (repository == null || author == null || workspaceId == null) return;
    final other = await showModalBottomSheet<ChatMember>(
      context: context,
      isScrollControlled: true,
      builder: (_) => MemberPickerSheet(
        members: repository.watchMembers(),
        myUid: author.uid,
      ),
    );
    if (other == null || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final dm = await repository.openDirectMessage(
        workspaceId: workspaceId,
        me: author,
        other: other,
      );
      if (!mounted) return;
      setState(() {
        _selectedChannelId = dm.id;
        _sidebarOpen = false;
      });
    } on ChatException catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final repository = _repository;
    final channelsStream = _channels;
    if (repository == null || channelsStream == null) {
      return const Center(child: Text('Chat is not connected.'));
    }

    return StreamBuilder<List<Channel>>(
      stream: channelsStream,
      builder: (context, snapshot) {
        final channels = snapshot.data ?? const <Channel>[];
        Channel? selected;
        for (final c in channels) {
          if (c.id == _selectedChannelId) selected = c;
        }

        final theme = Theme.of(context);
        _syncOpenChannel(selected?.id);
        final unread = _unread;
        final totalUnread = unread?.total ?? 0;
        return Row(
          children: [
            // Collapsed by default so the conversation gets the full width.
            if (_sidebarOpen) ...[
              SizedBox(
                width: 160,
                child: _ChannelSidebar(
                  channels: channels,
                  showArchived: _showArchived,
                  onToggleArchived: () =>
                      setState(() => _showArchived = !_showArchived),
                  unreadFor: (id) => unread?.countFor(id) ?? 0,
                  loading: !snapshot.hasData && !snapshot.hasError,
                  error: snapshot.hasError,
                  selectedId: _selectedChannelId,
                  canCreate: widget.author != null,
                  myUid: widget.author?.uid,
                  onSelect: (c) => setState(() {
                    _selectedChannelId = c.id;
                    _sidebarOpen = false;
                  }),
                  onCreate: _createChannel,
                  onStartDirect: _startDirectMessage,
                ),
              ),
              const VerticalDivider(width: 1),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: _sidebarOpen
                              ? 'Hide channels'
                              : 'Show channels',
                          icon: Badge(
                            key: const ValueKey('unread-total'),
                            isLabelVisible: !_sidebarOpen && totalUnread > 0,
                            label: Text(
                              totalUnread > 99 ? '99+' : '$totalUnread',
                            ),
                            child: Icon(
                              _sidebarOpen ? Icons.menu_open : Icons.menu,
                            ),
                          ),
                          onPressed: () =>
                              setState(() => _sidebarOpen = !_sidebarOpen),
                        ),
                        const SizedBox(width: 4),
                        if (selected != null && selected.isDirect) ...[
                          PersonAvatar(
                            uid: selected.partnerOf(widget.author?.uid) ?? '',
                            name: selected.titleFor(widget.author?.uid),
                            radius: 12,
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            selected == null
                                ? 'Channels'
                                : selected.titleFor(widget.author?.uid),
                            style: theme.textTheme.titleMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (selected?.projectId != null)
                          _LinkedProjectChip(channel: selected!),
                        if (selected != null &&
                            selected.canArchive &&
                            widget.author != null)
                          PopupMenuButton<String>(
                            tooltip: 'Channel menu',
                            onSelected: (_) =>
                                _setArchived(selected!, !selected.archived),
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'archive',
                                child: Text(
                                  selected!.archived
                                      ? 'Restore channel'
                                      : 'Archive channel',
                                ),
                              ),
                            ],
                          ),
                        if (selected?.type == ChannelType.standup &&
                            _workspaceId != null)
                          _StandupScheduleButton(
                            repository: repository,
                            workspaceId: _workspaceId!,
                            author: widget.author,
                            localTimeZone: widget.localTimeZone,
                          ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: selected == null
                        ? Center(
                            child: Text(
                              snapshot.hasData
                                  ? 'Select a channel.'
                                  : 'Loading channels…',
                            ),
                          )
                        : _ChannelPane(
                            key: ValueKey(selected.id),
                            channel: selected,
                            repository: repository,
                            author: widget.author,
                            pickAttachments: widget.pickAttachments,
                            onSeen: (newest) => _onSeen(selected!.id, newest),
                            onComposerFocused: () {
                              if (_sidebarOpen) {
                                setState(() => _sidebarOpen = false);
                              }
                            },
                            onRestore: () => _setArchived(selected!, false),
                          ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ChannelSidebar extends StatelessWidget {
  const _ChannelSidebar({
    required this.channels,
    required this.loading,
    required this.error,
    required this.selectedId,
    required this.canCreate,
    required this.onSelect,
    required this.onCreate,
    required this.unreadFor,
    required this.showArchived,
    required this.onToggleArchived,
    required this.myUid,
    required this.onStartDirect,
  });

  final List<Channel> channels;
  final String? myUid;
  final VoidCallback onStartDirect;
  final int Function(String channelId) unreadFor;
  final bool showArchived;
  final VoidCallback onToggleArchived;
  final bool loading;
  final bool error;
  final String? selectedId;
  final bool canCreate;
  final ValueChanged<Channel> onSelect;
  final VoidCallback onCreate;

  List<Channel> get archived => [
    for (final c in channels)
      if (c.archived && !c.isDirect) c,
  ];

  List<Channel> get direct => [
    for (final c in channels)
      if (c.isDirect) c,
  ];

  Widget _channelTile(BuildContext context, Channel c) {
    final theme = Theme.of(context);
    final count = c.archived ? 0 : unreadFor(c.id);
    final unread = count > 0;
    return ListTile(
      key: ValueKey('channel-${c.id}'),
      dense: true,
      selected: c.id == selectedId,
      horizontalTitleGap: 8,
      minLeadingWidth: 0,
      leading: c.isDirect
          ? PersonAvatar(
              uid: c.partnerOf(myUid) ?? '',
              name: c.titleFor(myUid),
              radius: 10,
            )
          : null,
      title: Text(
        c.titleFor(myUid),
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: unread ? FontWeight.w700 : null,
          color: c.archived ? theme.disabledColor : null,
        ),
      ),
      trailing: unread
          ? Container(
              key: ValueKey('unread-${c.id}'),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                count > 99 ? '99+' : '$count',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          : null,
      onTap: () => onSelect(c),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLowest,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text('Channels', style: theme.textTheme.labelLarge),
                ),
                if (canCreate)
                  IconButton(
                    tooltip: 'Create channel',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add, size: 20),
                    onPressed: onCreate,
                  ),
              ],
            ),
          ),
          if (loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          if (error)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text("Couldn't load channels."),
            ),
          for (final c in channels.where((c) => !c.archived && !c.isDirect))
            _channelTile(context, c),
          if (archived.isNotEmpty) ...[
            const Divider(height: 16),
            ListTile(
              dense: true,
              leading: Icon(
                showArchived ? Icons.expand_less : Icons.inventory_2_outlined,
                size: 18,
              ),
              title: Text(
                showArchived
                    ? 'Hide archived'
                    : 'Show archived (${archived.length})',
                style: theme.textTheme.bodySmall,
              ),
              onTap: onToggleArchived,
            ),
            if (showArchived)
              for (final c in archived) _channelTile(context, c),
          ],
          if (!loading && !error && canCreate) ...[
            const Divider(height: 16),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Direct messages',
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('new-dm'),
                    tooltip: 'New direct message',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add, size: 20),
                    onPressed: onStartDirect,
                  ),
                ],
              ),
            ),
            for (final c in direct) _channelTile(context, c),
          ],
        ],
      ),
    );
  }
}

class _ChannelPane extends StatefulWidget {
  const _ChannelPane({
    super.key,
    required this.channel,
    required this.repository,
    required this.author,
    required this.pickAttachments,
    required this.onSeen,
    required this.onComposerFocused,
    required this.onRestore,
  });

  /// Called with the newest message time shown, to mark it read (T-026).
  final ValueChanged<DateTime> onSeen;

  /// Called when the message box gets focus, to collapse the channel list.
  final VoidCallback onComposerFocused;

  /// Restores an archived channel (T-027).
  final VoidCallback onRestore;

  final Channel channel;
  final ChatRepository repository;
  final ChatAuthor? author;
  final Future<List<PendingAttachment>> Function() pickAttachments;

  @override
  State<_ChannelPane> createState() => _ChannelPaneState();
}

class _ChannelPaneState extends State<_ChannelPane> {
  late final Stream<List<ChatMessage>> _messages = widget.repository
      .watchMessages(widget.channel.id);
  late final Stream<List<ChatMember>> _members = widget.repository
      .watchMembers();

  /// Long-press actions on your own recent message (T-024).
  Future<void> _showMessageActions(ChatMessage message) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: Theme.of(sheet).colorScheme.error,
              ),
              title: const Text('Delete message'),
              subtitle: const Text('Removes it for everyone.'),
              onTap: () => Navigator.of(sheet).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (action != 'delete' || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete message?'),
        content: const Text(
          'It will be removed for everyone, with its attachments. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await widget.repository.deleteMessage(
        channelId: widget.channel.id,
        messageId: message.id,
      );
    } on ChatException catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: StreamBuilder<List<ChatMessage>>(
            stream: _messages,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(child: Text("Couldn't load messages."));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final messages = snapshot.data!;
              final newest = messages.isEmpty ? null : messages.last.createdAt;
              if (newest != null) widget.onSeen(newest);
              if (messages.isEmpty) {
                return Center(
                  child: Text(
                    widget.channel.isDirect
                        ? 'This is the start of your conversation with '
                              '${widget.channel.titleFor(widget.author?.uid)}.'
                        : 'No messages in #${widget.channel.name} yet.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                );
              }
              // Reversed list keeps the newest message pinned to the bottom.
              return ListView.builder(
                reverse: true,
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: messages.length,
                itemBuilder: (context, i) {
                  final message = messages[messages.length - 1 - i];
                  return _MessageTile(
                    message: message,
                    myUid: widget.author?.uid,
                    onLongPress: message.canBeDeletedBy(widget.author?.uid)
                        ? () => _showMessageActions(message)
                        : null,
                  );
                },
              );
            },
          ),
        ),
        const Divider(height: 1),
        if (widget.channel.archived)
          SafeArea(
            top: false,
            child: ListTile(
              key: const ValueKey('archived-banner'),
              leading: const Icon(Icons.inventory_2_outlined),
              title: const Text('This channel is archived.'),
              subtitle: const Text('Restore it to send messages.'),
              trailing: widget.author == null
                  ? null
                  : TextButton(
                      onPressed: widget.onRestore,
                      child: const Text('Restore'),
                    ),
            ),
          )
        else
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: (focused) {
              if (focused) widget.onComposerFocused();
            },
            child: RichComposer(
              hintText:
                  'Message ${widget.channel.titleFor(widget.author?.uid)}',
              enabled: widget.author != null,
              canAttach: widget.repository.supportsAttachments,
              pickAttachments: widget.pickAttachments,
              members: _members,
              myUid: widget.author?.uid,
              onSend: (body, attachments, mentionIds) =>
                  widget.repository.sendMessage(
                    channelId: widget.channel.id,
                    bodyMd: body,
                    author: widget.author!,
                    attachments: attachments,
                    mentionIds: mentionIds,
                  ),
            ),
          ),
      ],
    );
  }
}

/// `#standup` header button: shows the schedule and opens its settings (T-015).
class _StandupScheduleButton extends StatefulWidget {
  const _StandupScheduleButton({
    required this.repository,
    required this.workspaceId,
    required this.author,
    required this.localTimeZone,
  });

  final ChatRepository repository;
  final String workspaceId;
  final ChatAuthor? author;
  final Future<String> Function() localTimeZone;

  @override
  State<_StandupScheduleButton> createState() => _StandupScheduleButtonState();
}

class _StandupScheduleButtonState extends State<_StandupScheduleButton> {
  late final Stream<StandupConfig?> _config = widget.repository
      .watchStandupConfig(widget.workspaceId);

  Future<void> _edit(StandupConfig? current) async {
    final author = widget.author;
    if (author == null) return;
    final next = await showStandupSettingsSheet(
      context,
      current: current,
      localTimeZone: widget.localTimeZone,
    );
    if (next == null || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final done = next.enabled
        ? 'Standup scheduled for ${_timeOf(next).format(context)}.'
        : 'Standup bot turned off.';
    try {
      await widget.repository.saveStandupConfig(
        workspaceId: widget.workspaceId,
        config: next,
        author: author,
      );
      messenger?.showSnackBar(SnackBar(content: Text(done)));
    } on ChatException catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  static TimeOfDay _timeOf(StandupConfig c) =>
      TimeOfDay(hour: c.hour, minute: c.minute);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<StandupConfig?>(
      stream: _config,
      builder: (context, snapshot) {
        final config = snapshot.data;
        final on = config?.enabled ?? false;
        return Tooltip(
          message: 'Standup settings',
          child: TextButton.icon(
            key: const ValueKey('standup-settings'),
            onPressed: widget.author == null ? null : () => _edit(config),
            icon: Icon(on ? Icons.alarm_on : Icons.alarm_off, size: 18),
            label: Text(on ? _timeOf(config!).format(context) : 'Off'),
          ),
        );
      },
    );
  }
}

/// Date label above each standup kickoff (T-015).
class _DateDivider extends StatelessWidget {
  const _DateDivider({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Row(
        children: [
          const Expanded(child: Divider()),
          Container(
            key: const ValueKey('standup-date'),
            margin: const EdgeInsets.symmetric(horizontal: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
          ),
          const Expanded(child: Divider()),
        ],
      ),
    );
  }
}

/// Header shortcut to the channel's linked project (T-021).
class _LinkedProjectChip extends StatelessWidget {
  const _LinkedProjectChip({required this.channel});

  final Channel channel;

  @override
  Widget build(BuildContext context) {
    final open = ChatScope.maybeOf(context)?.onOpenProject;
    final projectId = channel.projectId!;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 160),
      child: ActionChip(
        avatar: const Icon(Icons.folder_outlined, size: 18),
        tooltip: 'Open linked project',
        label: Text(
          channel.projectName ?? 'Project',
          overflow: TextOverflow.ellipsis,
        ),
        onPressed: open == null ? null : () => open(projectId),
      ),
    );
  }
}

/// Task chip/card in a message (T-019), styled after the task mockup.
class _TaskRefCard extends StatelessWidget {
  const _TaskRefCard({required this.task, this.subtitle, this.onOpen});

  final TaskRef task;
  final String? subtitle;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      key: ValueKey('task-ref-${task.taskId}'),
      constraints: const BoxConstraints(maxWidth: 360),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
        color: scheme.surface,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.assignment_turned_in_outlined,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(task.title, style: theme.textTheme.titleSmall),
                        const SizedBox(height: 4),
                        TaskStatusPill(status: task.status),
                        if (subtitle != null) ...[
                          const SizedBox(height: 4),
                          Text(subtitle!, style: theme.textTheme.bodySmall),
                        ],
                      ],
                    ),
                  ),
                  if (onOpen != null) const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
          if (onOpen != null) ...[
            const Divider(height: 1),
            TextButton.icon(
              onPressed: onOpen,
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Open task'),
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({required this.message, this.myUid, this.onLongPress});

  final ChatMessage message;
  final String? myUid;

  /// Opens message actions; null when there are none for this user.
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The author's current name (T-006), else the one saved with it.
    final name =
        PeopleScope.profileOf(context, message.authorId)?.displayName ??
        ((message.authorName?.trim().isNotEmpty ?? false)
            ? message.authorName!.trim()
            : 'Unknown');
    final time = message.createdAt == null
        ? ''
        : TimeOfDay.fromDateTime(message.createdAt!.toLocal()).format(context);

    final mentionsMe = myUid != null && message.mentionIds.contains(myUid);
    final boardEvent = message.boardEvent;
    final standup = message.standup;
    final appName = boardEvent != null
        ? 'SebatPM'
        : standup != null
        ? 'Standup bot'
        : null;
    final taskRef = message.taskRef;
    final openTask = ChatScope.maybeOf(context)?.onOpenTask;

    final tile = Container(
      key: mentionsMe ? const ValueKey('mentions-me') : null,
      decoration: mentionsMe
          ? BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
              border: Border(
                left: BorderSide(color: theme.colorScheme.primary, width: 3),
              ),
            )
          : null,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (appName != null)
            CircleAvatar(
              radius: 16,
              backgroundColor: theme.colorScheme.primary,
              foregroundColor: theme.colorScheme.onPrimary,
              child: Icon(
                standup != null
                    ? Icons.smart_toy_outlined
                    : Icons.view_kanban_outlined,
                size: 18,
              ),
            )
          else
            PersonAvatar(uid: message.authorId, name: name),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        appName ?? name,
                        style: theme.textTheme.titleSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (appName != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text('APP', style: theme.textTheme.labelSmall),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Text(time, style: theme.textTheme.bodySmall),
                  ],
                ),
                const SizedBox(height: 2),
                if (boardEvent != null)
                  Text('Task status updated by $name')
                else if (message.bodyMd.isNotEmpty)
                  RichMarkdown(data: message.bodyMd),
                for (final a in message.attachments)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: AttachmentView(attachment: a),
                  ),
                if (taskRef != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _TaskRefCard(
                      task: taskRef,
                      subtitle: boardEvent == null
                          ? null
                          : 'Updated by $name${time.isEmpty ? '' : ' · $time'}',
                      onOpen: openTask == null ? null : () => openTask(taskRef),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    final Widget body = onLongPress == null
        ? tile
        : InkWell(
            key: ValueKey('message-${message.id}'),
            onLongPress: onLongPress,
            child: tile,
          );
    if (standup?.kind != StandupPostKind.kickoff) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DateDivider(label: standup!.dateLabel),
        body,
      ],
    );
  }
}

class _CreateChannelDialog extends StatefulWidget {
  const _CreateChannelDialog({required this.onCreate});

  final Future<Channel> Function(String rawName) onCreate;

  @override
  State<_CreateChannelDialog> createState() => _CreateChannelDialogState();
}

class _CreateChannelDialogState extends State<_CreateChannelDialog> {
  final _controller = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final normalized = ChannelNames.normalize(_controller.text);
    final error = ChannelNames.validate(normalized);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final channel = await widget.onCreate(_controller.text);
      if (mounted) Navigator.of(context).pop(channel);
    } on ChatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't create the channel.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = ChannelNames.normalize(_controller.text);
    return AlertDialog(
      title: const Text('Create channel'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        enabled: !_busy,
        onChanged: (_) => setState(() => _error = null),
        onSubmitted: (_) => unawaited(_submit()),
        decoration: InputDecoration(
          labelText: 'Name',
          prefixText: '#',
          hintText: 'e.g. design',
          helperText: preview.isEmpty ? null : 'Will be created as #$preview',
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: const Text('Create'),
        ),
      ],
    );
  }
}
