import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/chat_home_screen.dart';
import 'package:sebatpm/features/chat/chat_scope.dart';
import 'package:sebatpm/features/chat/data/attachment_storage.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';
import 'package:sebatpm/features/chat/data/chat_repository.dart';

const me = ChatAuthor(uid: 'me', displayName: 'Mia');
const general = 'default_general';

/// Records uploads instead of calling Firebase Storage.
class FakeAttachmentStorage implements AttachmentStorage {
  final uploads = <String, String>{}; // path -> contentType

  @override
  Future<String> upload({
    required String path,
    required Uint8List bytes,
    required String contentType,
  }) async {
    uploads[path] = contentType;
    return 'https://files.example/$path';
  }
}

PendingAttachment file(String name, String mime, int size) => PendingAttachment(
  name: name,
  mimeType: mime,
  sizeBytes: size,
  readBytes: () async => Uint8List(size),
);

void main() {
  late FakeFirebaseFirestore db;
  late FakeAttachmentStorage storage;
  late FirestoreChatRepository repo;

  setUp(() async {
    db = FakeFirebaseFirestore();
    storage = FakeAttachmentStorage();
    repo = FirestoreChatRepository(db, storage: storage);
    await TeamBootstrap(firestore: db).ensureReady();
  });

  group('AttachmentRules', () {
    test('accepts images and common documents up to 10 MB', () {
      for (final mime in [
        'image/png',
        'image/jpeg',
        'application/pdf',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      ]) {
        expect(
          AttachmentRules.validate(name: 'f', mimeType: mime, sizeBytes: 1),
          isNull,
          reason: mime,
        );
      }
      expect(
        AttachmentRules.validate(
          name: 'f',
          mimeType: 'image/png',
          sizeBytes: AttachmentRules.maxBytes,
        ),
        isNull,
      );
    });

    test('rejects oversize, empty and disallowed types', () {
      expect(
        AttachmentRules.validate(
          name: 'big.png',
          mimeType: 'image/png',
          sizeBytes: AttachmentRules.maxBytes + 1,
        ),
        'big.png is larger than 10 MB.',
      );
      expect(
        AttachmentRules.validate(
          name: 'e.pdf',
          mimeType: 'application/pdf',
          sizeBytes: 0,
        ),
        isNotNull,
      );
      for (final mime in [
        'application/x-msdownload',
        'image/svg+xml',
        'video/mp4',
      ]) {
        expect(
          AttachmentRules.validate(name: 'x', mimeType: mime, sizeBytes: 10),
          isNotNull,
          reason: mime,
        );
      }
    });

    test('safe file names', () {
      expect(
        AttachmentRules.safeFileName('my report (v2).pdf'),
        'my_report__v2_.pdf',
      );
      expect(AttachmentRules.safeFileName('../../etc'), '.._.._etc');
    });
  });

  group('repository', () {
    test('uploads, records metadata and attaches to the message', () async {
      await repo.sendMessage(
        channelId: general,
        bodyMd: 'see attached',
        author: me,
        attachments: [
          file('photo.png', 'image/png', 2048),
          file('spec.pdf', 'application/pdf', 4096),
        ],
      );

      final message = (await repo.watchMessages(general).first).single;
      expect(message.bodyMd, 'see attached');
      expect(message.attachments.map((a) => a.name), ['photo.png', 'spec.pdf']);
      expect(message.attachments.first.isImage, isTrue);
      expect(message.attachments.last.sizeBytes, 4096);

      final a = message.attachments.first;
      expect(
        a.storagePath,
        startsWith('channels/$general/${message.id}/${a.id}/'),
      );
      expect(a.downloadUrl, 'https://files.example/${a.storagePath}');
      expect(storage.uploads[a.storagePath], 'image/png');

      final meta = await db.collection('attachments').doc(a.id).get();
      expect(meta.data()?['uploadedBy'], 'me');
      expect(meta.data()?['messageId'], message.id);

      final raw = await db
          .doc('channels/$general/messages/${message.id}')
          .get();
      expect(raw.data()?['attachmentIds'], [
        for (final x in message.attachments) x.id,
      ]);
    });

    test(
      'attachment-only message is accepted; empty text-only is not',
      () async {
        await repo.sendMessage(
          channelId: general,
          bodyMd: '  ',
          author: me,
          attachments: [file('a.txt', 'text/plain', 5)],
        );
        final messages = await repo.watchMessages(general).first;
        expect(messages.single.bodyMd, isEmpty);
        expect(messages.single.attachments, hasLength(1));

        expect(
          () => repo.sendMessage(channelId: general, bodyMd: ' ', author: me),
          throwsA(isA<ChatException>()),
        );
      },
    );

    test('rejects invalid attachments before uploading anything', () async {
      for (final bad in [
        [file('big.png', 'image/png', AttachmentRules.maxBytes + 1)],
        [file('app.exe', 'application/x-msdownload', 10)],
        List.generate(6, (i) => file('f$i.txt', 'text/plain', 1)),
      ]) {
        await expectLater(
          repo.sendMessage(
            channelId: general,
            bodyMd: 'x',
            author: me,
            attachments: bad,
          ),
          throwsA(isA<ChatException>()),
        );
      }
      expect(storage.uploads, isEmpty);
      expect((await db.collection('attachments').get()).docs, isEmpty);
      expect(await repo.watchMessages(general).first, isEmpty);
    });

    test('rejects a file whose real size exceeds the limit', () async {
      final liar = PendingAttachment(
        name: 'liar.png',
        mimeType: 'image/png',
        sizeBytes: 10,
        readBytes: () async => Uint8List(AttachmentRules.maxBytes + 1),
      );
      await expectLater(
        repo.sendMessage(
          channelId: general,
          bodyMd: '',
          author: me,
          attachments: [liar],
        ),
        throwsA(isA<ChatException>()),
      );
      expect(storage.uploads, isEmpty);
    });

    test(
      'a refused upload surfaces a clear message and stores nothing',
      () async {
        final refusing = FirestoreChatRepository(
          db,
          storage: _RefusingStorage(),
        );
        await expectLater(
          refusing.sendMessage(
            channelId: general,
            bodyMd: 'x',
            author: me,
            attachments: [file('a.png', 'image/png', 10)],
          ),
          throwsA(
            isA<ChatException>().having(
              (e) => e.message,
              'message',
              'Upload of a.png was refused. Check the file type and size.',
            ),
          ),
        );
        expect(await repo.watchMessages(general).first, isEmpty);
        expect((await db.collection('attachments').get()).docs, isEmpty);
      },
    );

    test('without storage, attachments are unavailable', () async {
      final noStorage = FirestoreChatRepository(db);
      expect(noStorage.supportsAttachments, isFalse);
      await expectLater(
        noStorage.sendMessage(
          channelId: general,
          bodyMd: 'x',
          author: me,
          attachments: [file('a.txt', 'text/plain', 1)],
        ),
        throwsA(isA<ChatException>()),
      );
    });
  });

  group('screen', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> pumpChat(
      WidgetTester tester,
      List<PendingAttachment> Function() picker,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatScope(
              repository: repo,
              workspaceId: TeamBootstrap.defaultTeamId,
              child: ChatHomeScreen(
                author: me,
                pickAttachments: () async => picker(),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
    }

    testWidgets('attach a file, send it alone, and see it in the channel', (
      tester,
    ) async {
      await pumpChat(
        tester,
        () => [file('notes.pdf', 'application/pdf', 3000)],
      );

      await tester.tap(find.byTooltip('Attach'));
      await settle(tester);
      expect(
        find.text('notes.pdf · 3 KB'),
        findsOneWidget,
        reason: 'pending chip in composer',
      );

      final send = find.widgetWithIcon(IconButton, Icons.send);
      expect(
        tester.widget<IconButton>(send).onPressed,
        isNotNull,
        reason: 'attachment alone can be sent',
      );
      await tester.tap(send);
      await settle(tester);

      expect(find.byType(InputChip), findsNothing, reason: 'composer cleared');
      expect(
        find.widgetWithText(ActionChip, 'notes.pdf · 3 KB'),
        findsOneWidget,
      );
      expect(find.byTooltip('Open notes.pdf'), findsOneWidget);
      expect(storage.uploads, hasLength(1));
    });

    testWidgets('oversize and unsupported files are rejected with a message', (
      tester,
    ) async {
      await pumpChat(
        tester,
        () => [
          file('huge.png', 'image/png', AttachmentRules.maxBytes + 1),
          file('tool.exe', 'application/x-msdownload', 10),
        ],
      );

      await tester.tap(find.byTooltip('Attach'));
      await settle(tester);

      expect(find.byType(InputChip), findsNothing);
      expect(
        find.textContaining('huge.png is larger than 10 MB.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('tool.exe: this file type is not supported.'),
        findsOneWidget,
      );
      expect(storage.uploads, isEmpty);
    });

    testWidgets('a pending attachment can be removed before sending', (
      tester,
    ) async {
      await pumpChat(tester, () => [file('a.txt', 'text/plain', 10)]);

      await tester.tap(find.byTooltip('Attach'));
      await settle(tester);
      await tester.tap(find.byTooltip('Remove a.txt'));
      await settle(tester);

      expect(find.byType(InputChip), findsNothing);
      final send = find.widgetWithIcon(IconButton, Icons.send);
      expect(tester.widget<IconButton>(send).onPressed, isNull);
    });
  });
}

class _RefusingStorage implements AttachmentStorage {
  @override
  Future<String> upload({
    required String path,
    required Uint8List bytes,
    required String contentType,
  }) =>
      throw FirebaseException(plugin: 'firebase_storage', code: 'unauthorized');
}
