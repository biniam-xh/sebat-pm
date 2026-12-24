import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:sebatpm/features/projects/data/project_models.dart';
import 'package:sebatpm/features/projects/data/projects_repository.dart';

/// Live view of one project and everything its screens need: tasks, tags,
/// epics and members. Board, task detail and task editor share this.
class ProjectData extends ChangeNotifier {
  ProjectData(this.repository, this.projectId) {
    _subs = [
      repository.watchProject(projectId).listen((p) {
        project = p;
        projectLoaded = true;
        notifyListeners();
      }, onError: _fail),
      repository.watchTasks(projectId).listen((t) {
        tasks = t;
        notifyListeners();
      }, onError: _fail),
      repository.watchTags(projectId).listen((t) {
        tags = t;
        notifyListeners();
      }, onError: _fail),
      repository.watchEpics(projectId).listen((e) {
        epics = e;
        notifyListeners();
      }, onError: _fail),
      repository.watchMembers().listen((m) {
        members = m;
        notifyListeners();
      }, onError: _fail),
    ];
  }

  final ProjectsRepository repository;
  final String projectId;
  late final List<StreamSubscription<Object?>> _subs;

  Project? project;
  bool projectLoaded = false;
  List<Task>? tasks;
  List<Tag> tags = const [];
  List<Epic> epics = const [];
  List<Member> members = const [];
  Object? error;

  bool get ready => projectLoaded && tasks != null;

  Tag? tag(String id) => _find(tags, (t) => t.id == id);
  Epic? epic(String? id) => id == null ? null : _find(epics, (e) => e.id == id);
  Member? member(String uid) => _find(members, (m) => m.uid == uid);
  Task? task(String id) => _find(tasks ?? const [], (t) => t.id == id);

  /// Display name for [uid], even before the members list arrives.
  String nameOf(String uid) => member(uid)?.displayName ?? 'Member';

  static T? _find<T>(List<T> list, bool Function(T) test) {
    for (final item in list) {
      if (test(item)) return item;
    }
    return null;
  }

  void _fail(Object e) {
    error = e;
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
