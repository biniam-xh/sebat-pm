import 'package:sebatpm/data/integration/board_channel_poster.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/features/projects/data/project_models.dart';
import 'package:sebatpm/features/projects/data/projects_repository.dart';

/// Moves a task between board columns (T-011) and, when the project is linked
/// to a channel with posting on, announces the move there (T-020).
class TaskMover {
  const TaskMover({required this.repository, required this.poster});

  final ProjectsRepository repository;
  final BoardChannelPoster poster;

  Future<void> move({
    required Project project,
    required Task task,
    required TaskStatus to,
    required ProjectActor actor,
  }) async {
    final from = task.status;
    if (from == to) return;
    await repository.setTaskStatus(project.id, task.id, to);

    final channelId = project.channelId;
    if (channelId == null || !project.postBoardEvents) return;
    try {
      await poster.postStatusChange(
        channelId: channelId,
        task: task.copyWith(status: to).toRef(),
        fromStatus: from,
        toStatus: to,
        actorUid: actor.uid,
        actorName: actor.displayName,
      );
    } catch (_) {
      // The move itself succeeded; only the announcement failed.
      throw ProjectsException(
        'Moved to ${to.label}, but the update could not be posted to '
        '#${project.channelName ?? 'channel'}.',
      );
    }
  }
}
