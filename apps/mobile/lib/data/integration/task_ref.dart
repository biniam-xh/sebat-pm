/// Lightweight task reference for chat chips and deep links.
///
/// Tasks live under their project (`projects/{projectId}/tasks/{taskId}`), so
/// a reference carries both ids.
class TaskRef {
  const TaskRef({
    required this.projectId,
    required this.taskId,
    required this.title,
    required this.status,
  });

  final String projectId;
  final String taskId;
  final String title;
  final TaskStatus status;

  Map<String, Object?> toMap() => {
    'projectId': projectId,
    'taskId': taskId,
    'title': title,
    'status': status.wireName,
  };

  /// Null when [map] is missing or malformed (e.g. an older client wrote it).
  static TaskRef? fromMap(Object? map) {
    if (map is! Map) return null;
    final projectId = map['projectId'];
    final taskId = map['taskId'];
    final title = map['title'];
    final status = TaskStatus.tryParse(map['status']);
    if (projectId is! String ||
        taskId is! String ||
        title is! String ||
        status == null) {
      return null;
    }
    return TaskRef(
      projectId: projectId,
      taskId: taskId,
      title: title,
      status: status,
    );
  }
}

/// Fixed MVP status enum (matches architecture).
enum TaskStatus {
  backlog,
  ready,
  inProgress,
  inReview,
  done;

  String get wireName => switch (this) {
    TaskStatus.backlog => 'backlog',
    TaskStatus.ready => 'ready',
    TaskStatus.inProgress => 'in_progress',
    TaskStatus.inReview => 'in_review',
    TaskStatus.done => 'done',
  };

  /// Human label for columns, chips and chat posts.
  String get label => switch (this) {
    TaskStatus.backlog => 'Backlog',
    TaskStatus.ready => 'Ready',
    TaskStatus.inProgress => 'In progress',
    TaskStatus.inReview => 'In review',
    TaskStatus.done => 'Done',
  };

  static TaskStatus parse(String value) {
    return tryParse(value) ??
        (throw FormatException('Unknown task status: $value'));
  }

  static TaskStatus? tryParse(Object? value) => switch (value) {
    'backlog' => TaskStatus.backlog,
    'ready' => TaskStatus.ready,
    'in_progress' => TaskStatus.inProgress,
    'in_review' => TaskStatus.inReview,
    'done' => TaskStatus.done,
    _ => null,
  };
}
