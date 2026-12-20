import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';

/// Chat mode: realtime channels (T-014) and messages + composer (T-018).
///
/// Must not import `features/projects`.
class ChatHomeScreen extends StatefulWidget {
  const ChatHomeScreen({super.key, this.author});

  /// Signed-in sender; null disables creating channels and sending.
  final ChatAuthor? author;

  @override
  State<ChatHomeScreen> createState() => _ChatHomeScreenState();
}

class _ChatHomeScreenState extends State<ChatHomeScreen> {
  ChatRepository? _repository;
  String? _workspaceId;
  Stream<List<Channel>>? _channels;
  String? _selectedChannelId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = ChatScope.maybeOf(context);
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
      setState(() => _selectedChannelId = created.id);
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

        return Row(
          children: [
            SizedBox(
              width: 140,
              child: _ChannelSidebar(
                channels: channels,
                loading: !snapshot.hasData && !snapshot.hasError,
                error: snapshot.hasError,
                selectedId: _selectedChannelId,
                canCreate: widget.author != null,
                onSelect: (c) => setState(() => _selectedChannelId = c.id),
                onCreate: _createChannel,
              ),
            ),
            const VerticalDivider(width: 1),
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
  });

  final Channel channel;
  final ChatRepository repository;
  final ChatAuthor? author;

  @override
  State<_ChannelPane> createState() => _ChannelPaneState();
}

class _ChannelPaneState extends State<_ChannelPane> {
  late final Stream<List<ChatMessage>> _messages =
      widget.repository.watchMessages(widget.channel.id);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '#${widget.channel.name}',
            style: theme.textTheme.titleMedium,
          ),
        ),
        const Divider(height: 1),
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
                itemBuilder: (context, i) =>
                    _MessageTile(message: messages[messages.length - 1 - i]),
              );
            },
          ),
        ),
        const Divider(height: 1),
        _Composer(
          channel: widget.channel,
          enabled: widget.author != null,
          onSend: (body) => widget.repository.sendMessage(
            channelId: widget.channel.id,
            bodyMd: body,
            author: widget.author!,
          ),
        ),
      ],
    );
  }
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = (message.authorName?.trim().isNotEmpty ?? false)
        ? message.authorName!.trim()
        : 'Unknown';
    final time = message.createdAt == null
        ? ''
        : TimeOfDay.fromDateTime(message.createdAt!.toLocal()).format(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(radius: 16, child: Text(name[0].toUpperCase())),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        style: theme.textTheme.titleSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(time, style: theme.textTheme.bodySmall),
                  ],
                ),
                const SizedBox(height: 2),
                MarkdownBody(data: message.bodyMd, softLineBreak: true),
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
    required this.onSend,
  });

  final Channel channel;
  final bool enabled;
  final Future<void> Function(String body) onSend;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _controller = TextEditingController();
  bool _sending = false;

  bool get _canSend =>
      widget.enabled && !_sending && _controller.text.trim().isNotEmpty;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_canSend) {
      return;
    }
    final body = _controller.text;
    setState(() => _sending = true);
    try {
      await widget.onSend(body);
      _controller.clear();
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
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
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
