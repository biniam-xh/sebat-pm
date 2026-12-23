import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';

import 'package:sebatpm/app/app_shell.dart';
import 'package:sebatpm/app/router.dart';
import 'package:sebatpm/app/theme.dart';
import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/auth/auth_gate.dart';
import 'package:sebatpm/features/auth/auth_repository.dart';
import 'package:sebatpm/features/auth/auth_scope.dart';
import 'package:sebatpm/features/auth/firebase_auth_repository.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/attachment_storage.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';
import 'package:sebatpm/features/notifications/notifications_scope.dart';
import 'package:sebatpm/features/notifications/push_registrar.dart';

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
  final _openChannelRequests = ValueNotifier<String?>(null);

  late final AuthRepository _auth;
  late final FirebaseFirestore? _db;
  late final ChatRepository? _chat;
  late final PushRegistrar? _push;

  @override
  void initState() {
    super.initState();
    final firebaseReady = Firebase.apps.isNotEmpty;
    _auth = widget.authRepository ?? FirebaseAuthRepository();
    _db = widget.firestore ??
        (firebaseReady ? FirebaseFirestore.instance : null);
    final storage = widget.attachmentStorage ??
        (firebaseReady
            ? FirebaseAttachmentStorage(FirebaseStorage.instance)
            : null);
    final db = _db;
    _chat = db == null ? null : FirestoreChatRepository(db, storage: storage);
    _push = widget.pushRegistrar ??
        (firebaseReady && db != null
            ? FirebasePushRegistrar(
                messaging: FirebaseMessaging.instance,
                db: db,
                onOpenChannel: (id) => _openChannelRequests.value = id,
                onForeground: _showForegroundPush,
              )
            : null);
  }

  @override
  void dispose() {
    _openChannelRequests.dispose();
    super.dispose();
  }

  void _showForegroundPush(ForegroundPush push) {
    final channelId = push.channelId;
    _messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(push.title),
        action: channelId == null
            ? null
            : SnackBarAction(
                label: 'Open',
                onPressed: () => _openChannelRequests.value = channelId,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget app = MaterialApp(
      title: 'SebatPM',
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      scaffoldMessengerKey: _messengerKey,
      home: AuthGate(
        authRepository: _auth,
        bootstrap: TeamBootstrap(firestore: _db),
        push: _push,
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
        child: app,
      );
    }
    final push = _push;
    if (push != null) {
      app = NotificationsScope(registrar: push, child: app);
    }

    return AuthScope(repository: _auth, child: app);
  }
}
