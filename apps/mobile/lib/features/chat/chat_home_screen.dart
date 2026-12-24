import 'dart:async';

import 'package:flutter/material.dart';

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
  ValueNotifier<String?>? _openRequests;

  void _onOpenRequest() {
    final id = _openRequests?.value;
    if (id == null) return;
    setState(() => _selectedChannelId = id);
    _openRequests?.value = null;
  }

  @override
  void dispose() {
    _openRequests?.removeListener(_onOpenRequest);
    super.dispose();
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
      return;
    }
    if (scope.repository != _repository || scope.workspaceId != _workspaceId) {
      _repository = scope.repository;
      _workspaceId = scope.workspaceId;
      _channels = scope.repository.watchChannels(scope.workspaceId);
      _selectedChannelId = TeamBootstrap.channelIdFor(
        scope.workspaceId,
        TeamBootstrap.generalChannelName,
      );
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
        return Row(
          children: [
            // Collapsed by default so the conversation gets the full width.
            if (_sidebarOpen) ...[
              SizedBox(
                width: 160,
                child: _ChannelSidebar(
                  channels: channels,
                  loading: !snapshot.hasData && !snapshot.hasError,
                  error: snapshot.hasError,
                  selectedId: _selectedChannelId,
                  canCreate: widget.author != null,
                  onSelect: (c) => setState(() {
                    _selectedChannelId = c.id;
                    _sidebarOpen = false;
                  }),
                  onCreate: _createChannel,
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
                          icon: Icon(
                            _sidebarOpen ? Icons.menu_open : Icons.menu,
                          ),
                          onPressed: () =>
                              setState(() => _sidebarOpen = !_sidebarOpen),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            selected == null ? 'Channels' : '#${selected.name}',
                            style: theme.textTheme.titleMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (selected?.projectId != null)
                          _LinkedProjectChip(channel: selected!),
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
  });

  final List<Channel> channels;
  final bool loading;
  final bool error;
  final String? selectedId;
  final bool canCreate;
  final ValueChanged<Channel> onSelect;
  final VoidCallback onCreate;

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
          for (final c in channels)
            ListTile(
              dense: true,
              selected: c.id == selectedId,
              title: Text('#${c.name}', overflow: TextOverflow.ellipsis),
              onTap: () => onSelect(c),
            ),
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
  });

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
              if (messages.isEmpty) {
                return Center(
                  child: Text(
                    'No messages in #${widget.channel.name} yet.',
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
        RichComposer(
          hintText: 'Message #${widget.channel.name}',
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
    final name = (message.authorName?.trim().isNotEmpty ?? false)
        ? message.authorName!.trim()
        : 'Unknown';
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
