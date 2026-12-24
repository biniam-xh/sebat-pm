import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:sebatpm/data/content/rich_content.dart';

/// Opens [url] in another app (browser, viewer), reporting failure.
Future<void> openExternally(BuildContext context, String url) async {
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
            onPressed: () => openExternally(context, attachment.downloadUrl),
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
        onPressed: () => openExternally(context, attachment.downloadUrl),
      ),
    );
  }
}

/// An attachment as it appears under a message or comment: images inline
/// (tap for full screen), other files as a chip that opens the file.
class AttachmentView extends StatelessWidget {
  const AttachmentView({super.key, required this.attachment});

  final MessageAttachment attachment;

  @override
  Widget build(BuildContext context) => attachment.isImage
      ? _ImageAttachment(attachment: attachment)
      : _FileAttachment(attachment: attachment);
}

/// Markdown body with mention links highlighted; web links open outside.
class RichMarkdown extends StatelessWidget {
  const RichMarkdown({super.key, required this.data});

  final String data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MarkdownBody(
      data: data,
      softLineBreak: true,
      styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
        a: TextStyle(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
      onTapLink: (text, href, title) {
        // Mentions are not navigable yet; web links open outside.
        if (href == null || href.startsWith('${MentionText.scheme}:')) return;
        final uri = Uri.tryParse(href);
        if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
          unawaited(openExternally(context, href));
        }
      },
    );
  }
}
