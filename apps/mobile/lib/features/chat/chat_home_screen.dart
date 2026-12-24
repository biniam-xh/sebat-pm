import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:sebatpm/core/widgets/person_avatar.dart';
import 'package:sebatpm/core/widgets/task_status_style.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/attachment_storage.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';

/// Chat mode: realtime channels (T-014) and messages + composer (T-018).
///
/// Must not import `features/projects`.
class ChatHomeScreen extends StatefulWidget {
  const ChatHomeScreen({
    super.key,
    this.author,
    this.pickAttachments = pickAttachmentsFromDevice,
  });

  /// Signed-in sender; null disables creating channels and sending.
  final ChatAuthor? author;

  /// Opens a file picker; injectable for tests.
  final Future<List<PendingAttachment>> Function() pickAttachments;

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
                itemBuilder: (context, i) => _MessageTile(
                  message: messages[messages.length - 1 - i],
                  myUid: widget.author?.uid,
                ),
              );
            },
          ),
        ),
        const Divider(height: 1),
        _Composer(
          channel: widget.channel,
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
  const _MessageTile({required this.message, this.myUid});

  final ChatMessage message;
  final String? myUid;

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
    final taskRef = message.taskRef;
    final openTask = ChatScope.maybeOf(context)?.onOpenTask;

    return Container(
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
          if (boardEvent != null)
            CircleAvatar(
              radius: 16,
              backgroundColor: theme.colorScheme.primary,
              foregroundColor: theme.colorScheme.onPrimary,
              child: const Icon(Icons.view_kanban_outlined, size: 18),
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
                        boardEvent != null ? 'SebatPM' : name,
                        style: theme.textTheme.titleSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (boardEvent != null) ...[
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
                  MarkdownBody(
                    data: message.bodyMd,
                    softLineBreak: true,
                    styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
                      a: TextStyle(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTapLink: (text, href, title) {
                      // Mentions are not navigable yet; web links open outside.
                      if (href == null ||
                          href.startsWith('${MentionText.scheme}:')) {
                        return;
                      }
                      final uri = Uri.tryParse(href);
                      if (uri != null &&
                          (uri.scheme == 'https' || uri.scheme == 'http')) {
                        unawaited(_openExternally(context, href));
                      }
                    },
                  ),
                for (final a in message.attachments)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: a.isImage
                        ? _ImageAttachment(attachment: a)
                        : _FileAttachment(attachment: a),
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
  }
}

class _Composer extends StatefulWidget {
  const _Composer({
    required this.channel,
    required this.enabled,
    required this.canAttach,
    required this.pickAttachments,
    required this.members,
    required this.myUid,
    required this.onSend,
  });

  final Channel channel;
  final bool enabled;
  final bool canAttach;
  final Future<List<PendingAttachment>> Function() pickAttachments;
  final Stream<List<ChatMember>> members;
  final String? myUid;
  final Future<void> Function(
    String bodyMd,
    List<PendingAttachment> attachments,
    List<String> mentionIds,
  )
  onSend;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _controller = TextEditingController();
  final _pending = <PendingAttachment>[];
  bool _sending = false;

  /// Members picked from suggestions in this draft: uid -> display name.
  final _picked = <String, String>{};
  List<ChatMember> _members = const [];
  StreamSubscription<List<ChatMember>>? _membersSub;
  List<ChatMember> _suggestions = const [];

  @override
  void initState() {
    super.initState();
    _membersSub = widget.members.listen((m) => _members = m, onError: (_) {});
    _controller.addListener(_updateSuggestions);
  }

  void _updateSuggestions() {
    final cursor = _controller.selection.baseOffset;
    final query = MentionText.activeQuery(_controller.text, cursor);
    final next = query == null
        ? const <ChatMember>[]
        : MentionText.suggestions(_members, query, excludeUid: widget.myUid);
    if (next.length != _suggestions.length ||
        !next.every(_suggestions.contains)) {
      setState(() => _suggestions = next);
    }
  }

  void _pickMention(ChatMember member) {
    final text = _controller.text;
    final cursor = _controller.selection.baseOffset;
    final query = MentionText.activeQuery(text, cursor);
    if (query == null) return;
    final start = cursor - query.length - 1; // include '@'
    final inserted = '@${member.displayName} ';
    final next = text.replaceRange(start, cursor, inserted);
    _picked[member.uid] = member.displayName;
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + inserted.length),
    );
    setState(() => _suggestions = const []);
  }

  bool get _canSend =>
      widget.enabled &&
      !_sending &&
      (_controller.text.trim().isNotEmpty || _pending.isNotEmpty);

  @override
  void dispose() {
    _membersSub?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _attach() async {
    final List<PendingAttachment> picked;
    try {
      picked = await widget.pickAttachments();
    } catch (_) {
      _showError("Couldn't open the file picker.");
      return;
    }
    if (!mounted || picked.isEmpty) return;

    final errors = <String>[];
    final accepted = <PendingAttachment>[];
    for (final a in picked) {
      final error = AttachmentRules.validate(
        name: a.name,
        mimeType: a.mimeType,
        sizeBytes: a.sizeBytes,
      );
      if (error != null) {
        errors.add(error);
      } else if (_pending.length + accepted.length >=
          AttachmentRules.maxPerMessage) {
        errors.add(
          'Attach at most ${AttachmentRules.maxPerMessage} files per message.',
        );
        break;
      } else {
        accepted.add(a);
      }
    }
    setState(() => _pending.addAll(accepted));
    if (errors.isNotEmpty) _showError(errors.join('\n'));
  }

  Future<void> _send() async {
    if (!_canSend) {
      return;
    }
    final encoded = MentionText.encode(_controller.text, _picked);
    final attachments = List<PendingAttachment>.of(_pending);
    setState(() => _sending = true);
    try {
      await widget.onSend(encoded.bodyMd, attachments, encoded.mentionIds);
      _controller.clear();
      _pending.clear();
      _picked.clear();
    } on ChatException catch (e) {
      _showError(e.message);
    } catch (_) {
      _showError("Couldn't send the message. Try again.");
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_suggestions.isNotEmpty)
          Material(
            elevation: 2,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final m in _suggestions)
                  ListTile(
                    dense: true,
                    leading: PersonAvatar(
                      uid: m.uid,
                      name: m.displayName,
                      radius: 14,
                    ),
                    title: Text(m.displayName),
                    onTap: () => _pickMention(m),
                  ),
              ],
            ),
          ),
        if (_sending && _pending.isNotEmpty) const LinearProgressIndicator(),
        if (_pending.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final a in _pending)
                  InputChip(
                    avatar: Icon(
                      AttachmentRules.isImage(a.mimeType)
                          ? Icons.image_outlined
                          : Icons.insert_drive_file_outlined,
                      size: 18,
                    ),
                    label: Text(
                      '${a.name} · ${AttachmentRules.formatSize(a.sizeBytes)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                    deleteButtonTooltipMessage: 'Remove ${a.name}',
                    onDeleted: _sending
                        ? null
                        : () => setState(() => _pending.remove(a)),
                  ),
              ],
            ),
          ),
        // Keep the input clear of the gesture/home bar on edge-to-edge phones.
        SafeArea(
          top: false,
          left: false,
          right: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (widget.canAttach)
                  IconButton(
                    tooltip: 'Attach',
                    onPressed: widget.enabled && !_sending ? _attach : null,
                    icon: const Icon(Icons.attach_file),
                  ),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    enabled: widget.enabled,
                    minLines: 1,
                    maxLines: 5,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Message #${widget.channel.name}',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Send',
                  onPressed: _canSend ? _send : null,
                  icon: _sending
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> _openExternally(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final ok = await launchUrl(
    Uri.parse(url),
    mode: LaunchMode.externalApplication,
  );
  if (!ok) {
    messenger?.showSnackBar(
      const SnackBar(content: Text("Couldn't open the file.")),
    );
  }
}

class _ImageAttachment extends StatelessWidget {
  const _ImageAttachment({required this.attachment});

  final MessageAttachment attachment;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Image ${attachment.name}',
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => _ImageViewer(attachment: attachment),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200),
            child: Image.network(
              attachment.downloadUrl,
              fit: BoxFit.cover,
              loadingBuilder: (context, child, progress) => progress == null
                  ? child
                  : const SizedBox(
                      height: 120,
                      child: Center(child: CircularProgressIndicator()),
                    ),
              errorBuilder: (context, error, stack) =>
                  _FileAttachment(attachment: attachment),
            ),
          ),
        ),
      ),
    );
  }
}

class _ImageViewer extends StatelessWidget {
  const _ImageViewer({required this.attachment});

  final MessageAttachment attachment;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(attachment.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Open in another app',
            icon: const Icon(Icons.open_in_new),
            onPressed: () => _openExternally(context, attachment.downloadUrl),
          ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(child: Image.network(attachment.downloadUrl)),
      ),
    );
  }
}

class _FileAttachment extends StatelessWidget {
  const _FileAttachment({required this.attachment});

  final MessageAttachment attachment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: ActionChip(
        avatar: const Icon(Icons.insert_drive_file_outlined, size: 18),
        label: Text(
          '${attachment.name} · ${AttachmentRules.formatSize(attachment.sizeBytes)}',
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium,
        ),
        tooltip: 'Open ${attachment.name}',
        onPressed: () => _openExternally(context, attachment.downloadUrl),
      ),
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
