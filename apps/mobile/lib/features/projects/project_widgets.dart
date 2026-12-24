import 'package:flutter/material.dart';

import 'package:sebatpm/core/widgets/task_status_style.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/features/projects/data/project_models.dart';

/// Shows a Projects error (or any failure) as a snackbar.
void showProjectsError(BuildContext context, Object error) {
  final message = error is ProjectsException
      ? error.message
      : 'Something went wrong. Try again.';
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Readable text colour on top of [background].
Color onColor(Color background) =>
    ThemeData.estimateBrightnessForColor(background) == Brightness.dark
    ? Colors.white
    : Colors.black87;

/// Small coloured tag label.
class TagChip extends StatelessWidget {
  const TagChip({super.key, required this.tag, this.dense = true});

  final Tag tag;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final color = Color(tag.color);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 6 : 10,
        vertical: dense ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        tag.name,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Status label in the board's colour language.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status});

  final TaskStatus status;

  static Color colorFor(TaskStatus s) => taskStatusColor(s);

  @override
  Widget build(BuildContext context) => TaskStatusPill(status: status);
}

/// Row of colour swatches; [allowNone] adds a "no colour" choice.
class ColorPicker extends StatelessWidget {
  const ColorPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.allowNone = false,
  });

  final int? value;
  final ValueChanged<int?> onChanged;
  final bool allowNone;

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    Widget swatch(int? c) {
      final selected = c == value;
      return Semantics(
        selected: selected,
        button: true,
        label: c == null ? 'No colour' : 'Colour',
        child: InkWell(
          key: ValueKey('color-${c ?? 'none'}'),
          customBorder: const CircleBorder(),
          onTap: () => onChanged(c),
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: c == null ? null : Color(c),
              border: Border.all(
                color: selected
                    ? Theme.of(context).colorScheme.primary
                    : outline,
                width: selected ? 3 : 1,
              ),
            ),
            child: c == null
                ? Icon(Icons.block, size: 16, color: outline)
                : selected
                ? Icon(Icons.check, size: 16, color: onColor(Color(c)))
                : null,
          ),
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (allowNone) swatch(null),
        for (final c in LabelColors.values) swatch(c),
      ],
    );
  }
}

/// Generic form dialog: fields + a submit that may fail with a message.
class _FormDialog extends StatefulWidget {
  const _FormDialog({
    required this.title,
    required this.submitLabel,
    required this.builder,
    required this.onSubmit,
  });

  final String title;
  final String submitLabel;
  final Widget Function(BuildContext context, StateSetter setState) builder;
  final Future<void> Function() onSubmit;

  @override
  State<_FormDialog> createState() => _FormDialogState();
}

class _FormDialogState extends State<_FormDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSubmit();
      if (mounted) Navigator.of(context).pop(true);
    } on ProjectsException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't save. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            widget.builder(context, setState),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(widget.submitLabel),
        ),
      ],
    );
  }
}

/// Create or edit a project (T-007). Returns true when saved.
Future<bool> showProjectDialog(
  BuildContext context, {
  Project? initial,
  required Future<void> Function(String name, String description) onSave,
}) async {
  final name = TextEditingController(text: initial?.name);
  final description = TextEditingController(text: initial?.description);
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => _FormDialog(
      title: initial == null ? 'New project' : 'Edit project',
      submitLabel: initial == null ? 'Create' : 'Save',
      onSubmit: () => onSave(name.text, description.text),
      builder: (context, _) => Column(
        children: [
          TextField(
            key: const ValueKey('project-name'),
            controller: name,
            autofocus: true,
            maxLength: ProjectLimits.projectName,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          TextField(
            key: const ValueKey('project-description'),
            controller: description,
            maxLines: 3,
            maxLength: ProjectLimits.projectDescription,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
            ),
          ),
        ],
      ),
    ),
  );
  return saved ?? false;
}

/// Create or edit an epic (T-008). Returns true when saved.
Future<bool> showEpicDialog(
  BuildContext context, {
  Epic? initial,
  required Future<void> Function(String title, String description, int? color)
  onSave,
}) async {
  final title = TextEditingController(text: initial?.title);
  final description = TextEditingController(text: initial?.description);
  int? color = initial?.color ?? LabelColors.values.first;
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => _FormDialog(
      title: initial == null ? 'New epic' : 'Edit epic',
      submitLabel: initial == null ? 'Create' : 'Save',
      onSubmit: () => onSave(title.text, description.text, color),
      builder: (context, setState) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const ValueKey('epic-title'),
            controller: title,
            autofocus: true,
            maxLength: ProjectLimits.epicTitle,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Title'),
          ),
          TextField(
            key: const ValueKey('epic-description'),
            controller: description,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
            ),
          ),
          const SizedBox(height: 16),
          Text('Colour', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          ColorPicker(
            value: color,
            allowNone: true,
            onChanged: (c) => setState(() => color = c),
          ),
        ],
      ),
    ),
  );
  return saved ?? false;
}

/// Create or edit a tag (T-009). Returns true when saved.
Future<bool> showTagDialog(
  BuildContext context, {
  Tag? initial,
  required Future<void> Function(String name, int color) onSave,
}) async {
  final name = TextEditingController(text: initial?.name);
  var color = initial?.color ?? LabelColors.values[1];
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => _FormDialog(
      title: initial == null ? 'New tag' : 'Edit tag',
      submitLabel: initial == null ? 'Create' : 'Save',
      onSubmit: () => onSave(name.text, color),
      builder: (context, setState) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const ValueKey('tag-name'),
            controller: name,
            autofocus: true,
            maxLength: ProjectLimits.tagName,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 8),
          Text('Colour', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          ColorPicker(
            value: color,
            onChanged: (c) => setState(() => color = c ?? color),
          ),
        ],
      ),
    ),
  );
  return saved ?? false;
}

/// Yes/no confirmation. Returns true on confirm.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok ?? false;
}
