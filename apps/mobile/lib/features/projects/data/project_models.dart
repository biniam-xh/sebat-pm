import 'package:sebatpm/data/content/rich_content.dart';
import 'package:sebatpm/data/integration/task_ref.dart';

/// Who is acting in Projects (mapped from the auth session by the app shell,
/// so this feature stays auth-agnostic).
class ProjectActor {
  const ProjectActor({required this.uid, required this.displayName});

  final String uid;
  final String displayName;
}

/// A user error the UI can show as-is.
class ProjectsException implements UserMessageException {
  const ProjectsException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// `projects/{projectId}` (T-007, T-021).
class Project {
  const Project({
    required this.id,
    required this.workspaceId,
    required this.name,
    this.description = '',
    this.archived = false,
    this.channelId,
    this.channelName,
    this.postBoardEvents = true,
    this.columns = BoardColumns.all,
    this.createdBy,
    this.createdAt,
  });

  final String id;
  final String workspaceId;
  final String name;
  final String description;
  final bool archived;

  /// Linked chat channel (T-021); [channelName] is denormalized for display.
  final String? channelId;
  final String? channelName;

  /// Post board status changes to the linked channel (T-020).
  final bool postBoardEvents;

  /// Board columns this project uses, in workflow order (T-025).
  final List<TaskStatus> columns;
  final String? createdBy;
  final DateTime? createdAt;

  /// Statuses a task can be set to: the project's columns, plus [current]
  /// if it is somehow outside them so it never disappears from a picker.
  List<TaskStatus> statusChoices([TaskStatus? current]) => [
    for (final s in TaskStatus.values)
      if (columns.contains(s) || s == current) s,
  ];
}

/// Which status columns a project's board shows (T-025).
abstract final class BoardColumns {
  static const all = TaskStatus.values;
  static const minCount = 2;

  /// Known statuses from [raw], in workflow order; all of them when [raw] is
  /// missing or names fewer than [minCount].
  static List<TaskStatus> parse(Object? raw) {
    if (raw is! List) return all;
    final picked = {for (final w in raw) ?TaskStatus.tryParse(w)};
    if (picked.length < minCount) return all;
    return [
      for (final s in TaskStatus.values)
        if (picked.contains(s)) s,
    ];
  }
}

/// `projects/{projectId}/epics/{epicId}` (T-008).
class Epic {
  const Epic({
    required this.id,
    required this.title,
    this.description = '',
    this.color,
    this.createdAt,
  });

  final String id;
  final String title;
  final String description;

  /// ARGB colour value, or null for none.
  final int? color;
  final DateTime? createdAt;
}

/// `projects/{projectId}/tags/{tagId}` (T-009).
class Tag {
  const Tag({required this.id, required this.name, required this.color});

  final String id;
  final String name;

  /// ARGB colour value.
  final int color;
}

/// `projects/{projectId}/tasks/{taskId}` (T-010).
class Task {
  const Task({
    required this.id,
    required this.projectId,
    required this.title,
    this.descriptionMd = '',
    this.status = TaskStatus.backlog,
    this.epicId,
    this.assigneeIds = const [],
    this.tagIds = const [],
    this.createdBy,
    this.createdAt,
    this.updatedAt,
    this.archived = false,
  });

  final String id;
  final String projectId;
  final String title;
  final String descriptionMd;
  final TaskStatus status;
  final String? epicId;
  final List<String> assigneeIds;
  final List<String> tagIds;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final bool archived;

  TaskRef toRef() =>
      TaskRef(projectId: projectId, taskId: id, title: title, status: status);

  Task copyWith({TaskStatus? status}) => Task(
    id: id,
    projectId: projectId,
    title: title,
    descriptionMd: descriptionMd,
    status: status ?? this.status,
    epicId: epicId,
    assigneeIds: assigneeIds,
    tagIds: tagIds,
    createdBy: createdBy,
    createdAt: createdAt,
    updatedAt: updatedAt,
    archived: archived,
  );
}

/// `projects/{p}/tasks/{t}/comments/{c}` (T-013): markdown with mentions and
/// attachments, same shape as a chat message.
class TaskComment {
  const TaskComment({
    required this.id,
    required this.bodyMd,
    required this.authorId,
    this.authorName,
    this.createdAt,
    this.attachments = const [],
    this.mentionIds = const [],
  });

  final String id;
  final String bodyMd;
  final String authorId;
  final String? authorName;
  final DateTime? createdAt;
  final List<MessageAttachment> attachments;
  final List<String> mentionIds;
}

/// Editable task fields (create and update share them).
class TaskDraft {
  const TaskDraft({
    required this.title,
    this.descriptionMd = '',
    this.status = TaskStatus.backlog,
    this.epicId,
    this.assigneeIds = const [],
    this.tagIds = const [],
  });

  factory TaskDraft.of(Task t) => TaskDraft(
    title: t.title,
    descriptionMd: t.descriptionMd,
    status: t.status,
    epicId: t.epicId,
    assigneeIds: t.assigneeIds,
    tagIds: t.tagIds,
  );

  final String title;
  final String descriptionMd;
  final TaskStatus status;
  final String? epicId;
  final List<String> assigneeIds;
  final List<String> tagIds;
}

/// A workspace member who can be assigned to tasks.
class Member {
  const Member({required this.uid, required this.displayName});

  final String uid;
  final String displayName;
}

/// Field limits shared by the client and `firestore.rules`.
abstract final class ProjectLimits {
  static const projectName = 80;
  static const projectDescription = 500;
  static const epicTitle = 120;
  static const tagName = 30;
  static const taskTitle = 200;
  static const taskDescription = 10000;
  static const assignees = 20;
  static const tags = 20;
  static const comment = 4000;
}

/// Colours offered for epics and tags.
abstract final class LabelColors {
  static const values = <int>[
    0xFF2E7D32, // green
    0xFF1565C0, // blue
    0xFFC62828, // red
    0xFF6A1B9A, // purple
    0xFFE65100, // orange
    0xFF00695C, // teal
    0xFFAD1457, // pink
    0xFF4E342E, // brown
    0xFF546E7A, // grey
  ];
}

/// Board filters (T-012). Pure, so the board and tests share one rule.
class TaskFilter {
  const TaskFilter({
    this.assigneeIds = const {},
    this.tagIds = const {},
    this.assignedToMe = false,
  });

  /// Tasks assigned to any of these users.
  final Set<String> assigneeIds;

  /// Tasks carrying any of these tags.
  final Set<String> tagIds;

  /// Only tasks assigned to the current user.
  final bool assignedToMe;

  bool get isEmpty => assigneeIds.isEmpty && tagIds.isEmpty && !assignedToMe;

  int get activeCount =>
      assigneeIds.length + tagIds.length + (assignedToMe ? 1 : 0);

  TaskFilter copyWith({
    Set<String>? assigneeIds,
    Set<String>? tagIds,
    bool? assignedToMe,
  }) => TaskFilter(
    assigneeIds: assigneeIds ?? this.assigneeIds,
    tagIds: tagIds ?? this.tagIds,
    assignedToMe: assignedToMe ?? this.assignedToMe,
  );

  /// Groups combine with AND; values inside a group with OR.
  bool matches(Task task, {String? myUid}) {
    if (assignedToMe && (myUid == null || !task.assigneeIds.contains(myUid))) {
      return false;
    }
    if (assigneeIds.isNotEmpty && !task.assigneeIds.any(assigneeIds.contains)) {
      return false;
    }
    if (tagIds.isNotEmpty && !task.tagIds.any(tagIds.contains)) {
      return false;
    }
    return true;
  }

  List<Task> apply(List<Task> tasks, {String? myUid}) => [
    for (final t in tasks)
      if (matches(t, myUid: myUid)) t,
  ];
}
