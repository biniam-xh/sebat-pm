import 'package:flutter/material.dart';

import 'package:sebatpm/data/integration/task_ref.dart';

/// One colour per board status, shared by the board and chat task cards.
Color taskStatusColor(TaskStatus s) => switch (s) {
  TaskStatus.backlog => const Color(0xFF546E7A),
  TaskStatus.ready => const Color(0xFF1565C0),
  TaskStatus.inProgress => const Color(0xFFE65100),
  TaskStatus.inReview => const Color(0xFF6A1B9A),
  TaskStatus.done => const Color(0xFF2E7D32),
};

/// Rounded status pill.
class TaskStatusPill extends StatelessWidget {
  const TaskStatusPill({super.key, required this.status});

  final TaskStatus status;

  @override
  Widget build(BuildContext context) {
    final color = taskStatusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        status.label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
