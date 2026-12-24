import 'package:flutter/material.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

import 'package:sebatpm/features/chat/data/chat_models.dart';

/// The phone's IANA time zone, or 'UTC' when it cannot be read.
Future<String> deviceTimeZone() async {
  try {
    final info = await FlutterTimezone.getLocalTimezone();
    return info.identifier.isEmpty ? 'UTC' : info.identifier;
  } on Object {
    return 'UTC';
  }
}

/// Edits the standup schedule (T-015). Returns the config to save, or null.
Future<StandupConfig?> showStandupSettingsSheet(
  BuildContext context, {
  required StandupConfig? current,
  Future<String> Function() localTimeZone = deviceTimeZone,
}) async {
  final phoneZone = await localTimeZone();
  if (!context.mounted) return null;
  return showModalBottomSheet<StandupConfig>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _StandupSettingsSheet(
      initial: current ?? StandupConfig(timeZone: phoneZone),
      phoneZone: phoneZone,
    ),
  );
}

class _StandupSettingsSheet extends StatefulWidget {
  const _StandupSettingsSheet({required this.initial, required this.phoneZone});

  final StandupConfig initial;
  final String phoneZone;

  @override
  State<_StandupSettingsSheet> createState() => _StandupSettingsSheetState();
}

class _StandupSettingsSheetState extends State<_StandupSettingsSheet> {
  static const _dayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  late StandupConfig _config = widget.initial;

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _config.hour, minute: _config.minute),
    );
    if (picked != null) {
      setState(
        () => _config = _config.copyWith(
          hour: picked.hour,
          minute: picked.minute,
        ),
      );
    }
  }

  void _toggleDay(int day, bool on) {
    final days = {..._config.days};
    on ? days.add(day) : days.remove(day);
    setState(() => _config = _config.copyWith(days: [...days]..sort()));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final time = TimeOfDay(
      hour: _config.hour,
      minute: _config.minute,
    ).format(context);
    final noDays = _config.enabled && _config.days.isEmpty;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Standup bot', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'At the start time the bot pings everyone in #standup to post '
              'their update in one message, then tags whoever has not posted '
              'after the follow-up delay.',
              style: theme.textTheme.bodySmall,
            ),
            SwitchListTile(
              key: const ValueKey('standup-enabled'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Run the daily standup'),
              value: _config.enabled,
              onChanged: (v) =>
                  setState(() => _config = _config.copyWith(enabled: v)),
            ),
            ListTile(
              key: const ValueKey('standup-time'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: const Text('Start time'),
              trailing: Text(time, style: theme.textTheme.titleMedium),
              onTap: _pickTime,
            ),
            const SizedBox(height: 4),
            Text('Days', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var day = 1; day <= 7; day++)
                  FilterChip(
                    label: Text(_dayLabels[day - 1]),
                    selected: _config.days.contains(day),
                    onSelected: (on) => _toggleDay(day, on),
                  ),
              ],
            ),
            if (noDays)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Pick at least one day.',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: const ValueKey('standup-follow-up'),
              initialValue:
                  StandupConfig.followUpChoices.contains(
                    _config.followUpMinutes,
                  )
                  ? _config.followUpMinutes
                  : StandupConfig.defaultFollowUpMinutes,
              decoration: const InputDecoration(
                labelText: 'Ask missing people again after',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final m in StandupConfig.followUpChoices)
                  DropdownMenuItem(value: m, child: Text('$m minutes')),
              ],
              onChanged: (m) => setState(
                () => _config = _config.copyWith(followUpMinutes: m),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.public, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Time zone: ${_config.timeZone}',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                if (_config.timeZone != widget.phoneZone)
                  TextButton(
                    onPressed: () => setState(
                      () => _config = _config.copyWith(
                        timeZone: widget.phoneZone,
                      ),
                    ),
                    child: const Text("Use this phone's"),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: noDays
                      ? null
                      : () => Navigator.of(context).pop(_config),
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
