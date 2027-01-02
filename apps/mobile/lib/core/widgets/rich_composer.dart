import 'dart:async';

import 'package:flutter/material.dart';

import 'package:sebatpm/core/widgets/person_avatar.dart';
import 'package:sebatpm/data/content/rich_content.dart';

/// Text composer with @mention suggestions and attachments, shared by chat
/// messages (T-018/T-022/T-023) and task comments (T-013).
class RichComposer extends StatefulWidget {
  const RichComposer({
    super.key,
    required this.hintText,
    required this.enabled,
    required this.canAttach,
    required this.pickAttachments,
    required this.members,
    required this.myUid,
    required this.onSend,
  });

  final String hintText;
  final bool enabled;
  final bool canAttach;
  final Future<List<PendingAttachment>> Function() pickAttachments;
  final Stream<List<PersonRef>> members;
  final String? myUid;

  /// Throw a [UserMessageException] to show its message; anything else shows
  /// a generic error. The draft is kept unless this completes.
  final Future<void> Function(
    String bodyMd,
    List<PendingAttachment> attachments,
    List<String> mentionIds,
  )
  onSend;

  @override
  State<RichComposer> createState() => RichComposerState();
}

class RichComposerState extends State<RichComposer> {
  final _controller = TextEditingController();
  final _pending = <PendingAttachment>[];
  bool _sending = false;

  /// Members picked from suggestions in this draft: uid -> display name.
  final _picked = <String, String>{};
  List<PersonRef> _members = const [];
  StreamSubscription<List<PersonRef>>? _membersSub;
  List<PersonRef> _suggestions = const [];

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
        ? const <PersonRef>[]
        : MentionText.suggestions(_members, query, excludeUid: widget.myUid);
    if (next.length != _suggestions.length ||
        !next.every(_suggestions.contains)) {
      setState(() => _suggestions = next);
    }
  }

  void _pickMention(PersonRef member) {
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
          'Attach at most ${AttachmentRules.maxPerMessage} files at a time.',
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
    } on UserMessageException catch (e) {
      _showError(e.message);
    } catch (_) {
      _showError("Couldn't send. Try again.");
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
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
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
                    style: const TextStyle(fontSize: 16),
                    decoration: InputDecoration(
                      hintText: widget.hintText,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                    ).applyDefaults(_pillFields(Theme.of(context))),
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

/// The app's field style with fully rounded ends, like a chat app's message
/// box: each themed border keeps its color and width, only the radius changes.
InputDecorationThemeData _pillFields(ThemeData theme) {
  final base = theme.inputDecorationTheme;
  InputBorder? pill(InputBorder? b) => b is OutlineInputBorder
      ? b.copyWith(borderRadius: BorderRadius.circular(24))
      : b;
  return base.copyWith(
    border: pill(base.border),
    enabledBorder: pill(base.enabledBorder),
    disabledBorder: pill(base.disabledBorder),
    focusedBorder: pill(base.focusedBorder),
    errorBorder: pill(base.errorBorder),
    focusedErrorBorder: pill(base.focusedErrorBorder),
  );
}
