import 'package:flutter/material.dart';

import 'package:sebatpm/app/app_shell.dart';
import 'package:sebatpm/features/projects/project_board_screen.dart';
import 'package:sebatpm/features/projects/task_detail_screen.dart';

/// Named routes for the shell and deep links.
abstract final class AppRoutes {
  static const home = '/';
  static const chatChannel = '/chat';
  static const pmProjects = '/pm/projects';

  static String chatChannelPath(String channelId) => '$chatChannel/$channelId';
  static String pmProjectPath(String projectId) => '$pmProjects/$projectId';

  /// Tasks live under their project, so the route carries both ids (T-019).
  static String pmTaskPath(String projectId, String taskId) =>
      '$pmProjects/$projectId/tasks/$taskId';
}

abstract final class AppRouter {
  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    final name = settings.name ?? AppRoutes.home;
    MaterialPageRoute<void> page(Widget child) =>
        MaterialPageRoute<void>(settings: settings, builder: (_) => child);

    if (name == AppRoutes.home) return page(const AppShell());

    if (name.startsWith('${AppRoutes.chatChannel}/')) {
      final channelId = name.substring(AppRoutes.chatChannel.length + 1);
      return page(AppShell(key: ValueKey('chat-$channelId')));
    }

    if (name.startsWith('${AppRoutes.pmProjects}/')) {
      final parts = name
          .substring(AppRoutes.pmProjects.length + 1)
          .split('/')
          .where((p) => p.isNotEmpty)
          .toList();
      if (parts.length == 1) {
        return page(ProjectBoardScreen(projectId: parts[0]));
      }
      if (parts.length == 3 && parts[1] == 'tasks') {
        return page(TaskDetailScreen(projectId: parts[0], taskId: parts[2]));
      }
    }

    return page(
      Scaffold(
        appBar: AppBar(),
        body: Center(child: Text('Unknown route: ${settings.name}')),
      ),
    );
  }
}
