import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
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

/// App bootstrap: theme + auth gate + routing stubs.
class SebatPmApp extends StatelessWidget {
  const SebatPmApp({
    super.key,
    this.authRepository,
    this.firestore,
    this.attachmentStorage,
  });

  /// Injectable for tests; defaults to [FirebaseAuthRepository].
  final AuthRepository? authRepository;

  /// Injectable for tests; defaults to the Firebase instance when Firebase is
  /// initialized. Without either, Chat shows a not-connected state.
  final FirebaseFirestore? firestore;

  /// Injectable for tests; defaults to Firebase Storage when Firebase is
  /// initialized. Without either, the composer hides the attach button.
  final AttachmentStorage? attachmentStorage;

  @override
  Widget build(BuildContext context) {
    final auth = authRepository ?? FirebaseAuthRepository();
    final firebaseReady = Firebase.apps.isNotEmpty;
    final db = firestore ?? (firebaseReady ? FirebaseFirestore.instance : null);
    final storage = attachmentStorage ??
        (firebaseReady
            ? FirebaseAttachmentStorage(FirebaseStorage.instance)
            : null);

    Widget app = MaterialApp(
      title: 'SebatPM',
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      home: AuthGate(
        authRepository: auth,
        bootstrap: TeamBootstrap(firestore: db),
        child: const AppShell(),
      ),
      onGenerateRoute: AppRouter.onGenerateRoute,
    );

    if (db != null) {
      app = ChatScope(
        repository: FirestoreChatRepository(db, storage: storage),
        workspaceId: TeamBootstrap.defaultTeamId,
        child: app,
      );
    }

    return AuthScope(repository: auth, child: app);
  }
}
