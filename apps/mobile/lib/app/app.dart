import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:sebatpm/app/app_shell.dart';
import 'package:sebatpm/app/router.dart';
import 'package:sebatpm/app/theme.dart';
import 'package:sebatpm/core/widgets/people_scope.dart';
import 'package:sebatpm/data/integration/board_channel_poster.dart';
import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/auth/auth_gate.dart';
import 'package:sebatpm/features/auth/auth_repository.dart';
import 'package:sebatpm/features/auth/auth_scope.dart';
import 'package:sebatpm/features/auth/firebase_auth_repository.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/attachment_storage.dart';
import 'package:sebatpm/features/chat/data/chat_integration.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';
import 'package:sebatpm/features/notifications/notifications_scope.dart';
import 'package:sebatpm/features/notifications/push_registrar.dart';
import 'package:sebatpm/features/notifications/local_notifier.dart';
import 'package:sebatpm/features/projects/data/project_models.dart';
import 'package:sebatpm/features/projects/data/projects_repository.dart';
import 'package:sebatpm/features/projects/projects_scope.dart';
import 'package:sebatpm/features/settings/notification_prefs.dart';
import 'package:sebatpm/features/settings/settings_screen.dart';
import 'package:sebatpm/features/team/member_gate.dart';
import 'package:sebatpm/features/team/team_repository.dart';

/// App bootstrap: theme + auth gate + routing stubs.
class SebatPmApp extends StatefulWidget {
  const SebatPmApp({
    super.key,
    this.authRepository,
    this.firestore,
    this.attachmentStorage,
    this.pushRegistrar,
  });

  /// Injectable for tests; defaults to [FirebaseAuthRepository].
  final AuthRepository? authRepository;

  /// Injectable for tests; defaults to the Firebase instance when Firebase is
  /// initialized. Without either, Chat shows a not-connected state.
  final FirebaseFirestore? firestore;

  /// Injectable for tests; defaults to Firebase Storage when Firebase is
  /// initialized. Without either, the composer hides the attach button.
  final AttachmentStorage? attachmentStorage;

  /// Injectable for tests; defaults to FCM when Firebase is initialized.
  final PushRegistrar? pushRegistrar;

  @override
  State<SebatPmApp> createState() => _SebatPmAppState();
}

class _SebatPmAppState extends State<SebatPmApp> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _openChannelRequests = ValueNotifier<String?>(null);

  /// The chat channel on screen, whose pushes are not shown (T-028).
  final _visibleChannel = ValueNotifier<String?>(null);

  late final AuthRepository _auth;
  late final FirebaseFirestore? _db;
  late final ChatRepository? _chat;
  late final ProjectsRepository? _projects;
  late final FirestoreChannelDirectory? _channelDirectory;
  late final FirestoreBoardChannelPoster? _boardPoster;
  late final PushRegistrar? _push;
  late final NotificationPrefsRepository? _notificationPrefs;
  late final TeamRepository? _team;

  /// The signed-in member (T-006), once they have joined.
  final _session = ValueNotifier<MemberSession?>(null);

  /// Active members' names and photos, while a member is signed in.
  final _people = ValueNotifier<Map<String, PersonProfile>>(const {});
  StreamSubscription<Map<String, PersonProfile>>? _peopleSub;

  @override
  void initState() {
    super.initState();
    final firebaseReady = Firebase.apps.isNotEmpty;
    _auth = widget.authRepository ?? FirebaseAuthRepository();
    _db =
        widget.firestore ?? (firebaseReady ? FirebaseFirestore.instance : null);
    final storage =
        widget.attachmentStorage ??
        (firebaseReady
            ? FirebaseAttachmentStorage(FirebaseStorage.instance)
            : null);
    final db = _db;
    final chat = db == null
        ? null
        : FirestoreChatRepository(db, storage: storage);
    _chat = chat;
    _projects = db == null
        ? null
        : FirestoreProjectsRepository(db, storage: storage);
    _channelDirectory = db == null || chat == null
        ? null
        : FirestoreChannelDirectory(db, chat);
    _boardPoster = db == null ? null : FirestoreBoardChannelPoster(db);
    _notificationPrefs = db == null
        ? null
        : FirestoreNotificationPrefsRepository(db);
    _team = db == null ? null : FirestoreTeamRepository(db, storage: storage);
    _push =
        widget.pushRegistrar ??
        (firebaseReady && db != null
            ? FirebasePushRegistrar(
                messaging: FirebaseMessaging.instance,
                db: db,
                onOpenChannel: (id) => _openChannelRequests.value = id,
                onOpenTask: _openTaskById,
                onForeground: _showForegroundPush,
                // The browser shows web pushes itself (T-031).
                localNotifier: kIsWeb ? null : DeviceLocalNotifier(),
                isChannelOnScreen: (id) => _visibleChannel.value == id,
              )
            : null);
  }

  @override
  void dispose() {
    _peopleSub?.cancel();
    _openChannelRequests.dispose();
    _visibleChannel.dispose();
    _session.dispose();
    _people.dispose();
    super.dispose();
  }

  /// Follows the team's profiles only while a member is signed in; the
  /// rules refuse them to anyone else.
  void _onSession(MemberSession? session) {
    if (!mounted) return;
    final wasIn = _session.value != null;
    _session.value = session;
    final team = _team;
    if (session != null && !wasIn && team != null) {
      _peopleSub?.cancel();
      _peopleSub = team.watchPeople().listen(
        (people) => _people.value = people,
        onError: (Object e) => debugPrint('People stream failed: $e'),
      );
    } else if (session == null && wasIn) {
      _peopleSub?.cancel();
      _peopleSub = null;
      _people.value = const {};
    }
  }

  void _showForegroundPush(ForegroundPush push) {
    final channelId = push.channelId;
    final projectId = push.projectId;
    final taskId = push.taskId;
    final VoidCallback? open = projectId != null && taskId != null
        ? () => _openTaskById(projectId, taskId)
        : channelId != null
        ? () => _openChannelRequests.value = channelId
        : null;
    _messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(push.title),
        action: open == null
            ? null
            : SnackBarAction(label: 'Open', onPressed: open),
      ),
    );
  }

  /// Opens a task from a notification (T-013). The navigator may not exist
  /// yet on a cold start, so wait for the first frame.
  void _openTaskById(String projectId, String taskId) {
    void push() => _navigatorKey.currentState?.pushNamed(
      AppRoutes.pmTaskPath(projectId, taskId),
    );
    if (_navigatorKey.currentState != null) {
      push();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => push());
    }
  }

  /// Current user as Projects sees it (keeps that feature auth-agnostic).
  ProjectActor? _projectActor() {
    final user = _auth.currentUser;
    if (user == null) return null;
    return ProjectActor(
      uid: user.uid,
      displayName:
          _session.value?.displayName ??
          user.displayName ??
          user.email ??
          'Member',
    );
  }

  /// From Projects into Chat: close pushed PM screens, then open the channel.
  void _openChannel(String channelId) {
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    _openChannelRequests.value = channelId;
  }

  void _openTask(TaskRef task) => _navigatorKey.currentState?.pushNamed(
    AppRoutes.pmTaskPath(task.projectId, task.taskId),
  );

  void _openProject(String projectId) =>
      _navigatorKey.currentState?.pushNamed(AppRoutes.pmProjectPath(projectId));

  @override
  Widget build(BuildContext context) {
    Widget app = MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'SebatPM',
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      scaffoldMessengerKey: _messengerKey,
      home: AuthGate(
        authRepository: _auth,
        bootstrap: TeamBootstrap(firestore: _db),
        push: _push,
        team: _team,
        onSession: _onSession,
        child: const AppShell(),
      ),
      onGenerateRoute: AppRouter.onGenerateRoute,
    );

    final chat = _chat;
    if (chat != null) {
      app = ChatScope(
        repository: chat,
        workspaceId: TeamBootstrap.defaultTeamId,
        openChannelRequests: _openChannelRequests,
        visibleChannel: _visibleChannel,
        onOpenTask: _projects == null ? null : _openTask,
        onOpenProject: _projects == null ? null : _openProject,
        child: app,
      );
    }
    final projects = _projects;
    if (projects != null) {
      app = ProjectsScope(
        repository: projects,
        workspaceId: TeamBootstrap.defaultTeamId,
        actor: _projectActor,
        poster: _boardPoster ?? const NoOpBoardChannelPoster(),
        channels: _channelDirectory,
        onOpenChannel: _chat == null ? null : _openChannel,
        child: app,
      );
    }
    final push = _push;
    if (push != null) {
      app = NotificationsScope(registrar: push, child: app);
    }
    final prefs = _notificationPrefs;
    if (prefs != null) {
      app = SettingsScope(notificationPrefs: prefs, child: app);
    }

    final team = _team;
    if (team != null) {
      final inner = app;
      app = ValueListenableBuilder<MemberSession?>(
        valueListenable: _session,
        builder: (_, session, _) => MemberScope(
          repository: team,
          session: session,
          child: ValueListenableBuilder<Map<String, PersonProfile>>(
            valueListenable: _people,
            builder: (_, people, _) =>
                PeopleScope(people: people, child: inner),
          ),
        ),
      );
    }

    return AuthScope(repository: _auth, child: app);
  }
}
