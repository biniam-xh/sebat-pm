import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:sebatpm/data/integration/task_ref.dart';
import 'package:sebatpm/data/team/team_bootstrap.dart';
import 'package:sebatpm/features/chat/data/attachment_storage.dart';
import 'package:sebatpm/features/chat/data/chat_models.dart';

/// Chat persistence boundary (Track C).
abstract class ChatRepository {
  /// Realtime channels of [workspaceId]: `#general`, then `#standup`, then
  /// the rest by name. With [memberUid], that member's direct messages
  /// (T-029) follow, by the other member's name.
  Stream<List<Channel>> watchChannels(String workspaceId, {String? memberUid});

  /// Opens the direct message between [me] and [other], starting it if
  /// needed (T-029). Throws [ChatException] when refused.
  Future<Channel> openDirectMessage({
    required String workspaceId,
    required ChatAuthor me,
    required ChatMember other,
  });

  /// Creates a custom channel. Throws [ChatException] when the name is invalid
  /// or already taken in the workspace.
  Future<Channel> createChannel({
    required String workspaceId,
    required String rawName,
    required ChatAuthor author,
  });

  /// Realtime messages of a channel, oldest first (most recent [limit]).
  Stream<List<ChatMessage>> watchMessages(String channelId, {int limit});

  /// Sends a markdown message with optional attachments. Throws
  /// [ChatException] when there is neither text nor an attachment, or when an
  /// attachment breaks [AttachmentRules].
  Future<void> sendMessage({
    required String channelId,
    required String bodyMd,
    required ChatAuthor author,
    List<PendingAttachment> attachments,
    List<String> mentionIds,
  });

  /// Deletes one of your own messages (T-024). Throws [ChatException] when
  /// the server refuses, e.g. after [MessageDeletion.window].
  Future<void> deleteMessage({
    required String channelId,
    required String messageId,
  });

  /// Whether this repository can upload attachments.
  bool get supportsAttachments;

  /// Realtime members (signed-in users) for mention suggestions (T-023).
  Stream<List<ChatMember>> watchMembers();

  /// Archives or restores a custom channel (T-027).
  Future<void> setChannelArchived(String channelId, bool archived);

  /// When [uid] last read each channel (T-026), by channel id.
  Stream<Map<String, DateTime>> watchReadMarks(String uid);

  /// Records that [uid] has read [channelId] up to [at].
  Future<void> markRead(String uid, String channelId, DateTime at);

  /// The time unread counting starts for [uid] in channels they never
  /// opened; set once, so existing history does not show as unread.
  Future<DateTime> readBaseline(String uid);

  /// Messages in [channelId] after [since] by others than [myUid] (capped at
  /// [cap]).
  Stream<int> watchUnreadCount(
    String channelId, {
    required DateTime since,
    required String myUid,
    int cap,
  });

  /// The workspace's standup schedule (T-015); null until someone sets it.
  Stream<StandupConfig?> watchStandupConfig(String workspaceId);

  /// Saves the standup schedule. Throws [ChatException] when refused.
  Future<void> saveStandupConfig({
    required String workspaceId,
    required StandupConfig config,
    required ChatAuthor author,
  });
}

class FirestoreChatRepository implements ChatRepository {
  FirestoreChatRepository(this._db, {this._storage});

  static const maxMessageLength = 4000;
  static const defaultMessageLimit = 100;

  final FirebaseFirestore _db;
  final AttachmentStorage? _storage;

  @override
  bool get supportsAttachments => _storage != null;

  CollectionReference<Map<String, dynamic>> get _channels =>
      _db.collection('channels');

  @override
  Stream<List<Channel>> watchChannels(String workspaceId, {String? memberUid}) {
    // Equality filters only, sorted client-side: no composite index needed.
    // The type filter lets the rules prove the query holds no one else's
    // direct messages (T-029).
    final public = _channels
        .where('workspaceId', isEqualTo: workspaceId)
        .where(
          'type',
          whereIn: [for (final t in ChannelType.public) t.name],
        )
        .snapshots()
        .map((snap) {
          final channels = snap.docs.map(_channelFromDoc).toList()
            ..sort((a, b) {
              final byType = _typeOrder(a.type).compareTo(_typeOrder(b.type));
              return byType != 0 ? byType : a.name.compareTo(b.name);
            });
          return channels;
        });
    if (memberUid == null) return public;

    final direct = _channels
        .where('members', arrayContains: memberUid)
        .snapshots()
        .map((snap) {
          final dms = [
            for (final doc in snap.docs)
              if (doc.data()['type'] == ChannelType.dm.name &&
                  doc.data()['workspaceId'] == workspaceId)
                _channelFromDoc(doc),
          ];
          dms.sort(
            (a, b) => a
                .titleFor(memberUid)
                .toLowerCase()
                .compareTo(b.titleFor(memberUid).toLowerCase()),
          );
          return dms;
        });
    return _combine(public, direct);
  }

  /// Emits public channels followed by direct messages once both arrived;
  /// a failing direct-message query leaves the channels working.
  static Stream<List<Channel>> _combine(
    Stream<List<Channel>> public,
    Stream<List<Channel>> direct,
  ) {
    late StreamController<List<Channel>> controller;
    StreamSubscription<List<Channel>>? publicSub;
    StreamSubscription<List<Channel>>? directSub;
    List<Channel>? channels;
    var dms = const <Channel>[];
    var dmsReady = false;
    void emit() {
      final c = channels;
      if (c != null && dmsReady) controller.add([...c, ...dms]);
    }

    controller = StreamController<List<Channel>>(
      onListen: () {
        publicSub = public.listen((c) {
          channels = c;
          emit();
        }, onError: controller.addError);
        directSub = direct.listen(
          (d) {
            dms = d;
            dmsReady = true;
            emit();
          },
          onError: (Object _) {
            dmsReady = true;
            emit();
          },
        );
      },
      onCancel: () async {
        await publicSub?.cancel();
        await directSub?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Future<Channel> openDirectMessage({
    required String workspaceId,
    required ChatAuthor me,
    required ChatMember other,
  }) async {
    if (other.uid == me.uid) {
      throw const ChatException("You can't message yourself.");
    }
    final members = DirectMessages.membersOf(me.uid, other.uid);
    final ref = _channels.doc(DirectMessages.idFor(me.uid, other.uid));
    try {
      final existing = await ref.get();
      if (!existing.exists) {
        try {
          await ref.set({
            'workspaceId': workspaceId,
            'name': 'dm',
            'type': ChannelType.dm.name,
            'members': members,
            'memberNames': {
              me.uid: me.displayName ?? 'Member',
              other.uid: other.displayName,
            },
            'createdBy': me.uid,
            'createdAt': FieldValue.serverTimestamp(),
          });
        } on FirebaseException catch (e) {
          // The other member started it at the same moment: use theirs.
          if (e.code != 'permission-denied' || !(await ref.get()).exists) {
            rethrow;
          }
        }
      }
      return _channelFromDoc(await ref.get());
    } on FirebaseException catch (e) {
      throw ChatException("Couldn't open the conversation (${e.code}).");
    }
  }

  @override
  Future<Channel> createChannel({
    required String workspaceId,
    required String rawName,
    required ChatAuthor author,
  }) async {
    final name = ChannelNames.normalize(rawName);
    final error = ChannelNames.validate(name);
    if (error != null) {
      throw ChatException(error);
    }

    // Deterministic id makes "name unique within workspace" atomic.
    final id = TeamBootstrap.channelIdFor(workspaceId, name);
    final ref = _channels.doc(id);
    await _db.runTransaction((tx) async {
      final existing = await tx.get(ref);
      if (existing.exists) {
        throw ChatException('#$name already exists.');
      }
      tx.set(ref, {
        'workspaceId': workspaceId,
        'name': name,
        'type': ChannelType.custom.name,
        'createdBy': author.uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });

    return Channel(
      id: id,
      workspaceId: workspaceId,
      name: name,
      type: ChannelType.custom,
      createdBy: author.uid,
    );
  }

  @override
  Stream<List<ChatMessage>> watchMessages(
    String channelId, {
    int limit = defaultMessageLimit,
  }) {
    return _channels
        .doc(channelId)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.reversed.map(_messageFromDoc).toList());
  }

  @override
  Future<void> sendMessage({
    required String channelId,
    required String bodyMd,
    required ChatAuthor author,
    List<PendingAttachment> attachments = const [],
    List<String> mentionIds = const [],
  }) async {
    final body = bodyMd.trim();
    if (body.isEmpty && attachments.isEmpty) {
      throw const ChatException('Message is empty.');
    }
    if (body.length > maxMessageLength) {
      throw const ChatException(
        'Message is too long (max $maxMessageLength characters).',
      );
    }
    if (attachments.length > AttachmentRules.maxPerMessage) {
      throw const ChatException(
        'Attach at most ${AttachmentRules.maxPerMessage} files per message.',
      );
    }
    for (final a in attachments) {
      final error = AttachmentRules.validate(
        name: a.name,
        mimeType: a.mimeType,
        sizeBytes: a.sizeBytes,
      );
      if (error != null) throw ChatException(error);
    }
    final storage = _storage;
    if (attachments.isNotEmpty && storage == null) {
      throw const ChatException('Attachments are not available.');
    }

    final messageRef = _channels.doc(channelId).collection('messages').doc();
    final uploaded = <MessageAttachment>[];
    for (final a in attachments) {
      final bytes = await a.readBytes();
      // Re-check the real size; the picker's reported size can be stale.
      if (bytes.length > AttachmentRules.maxBytes) {
        throw ChatException('${a.name} is larger than 10 MB.');
      }
      final attachmentId = _db.collection('attachments').doc().id;
      final path =
          'channels/$channelId/${messageRef.id}/$attachmentId/'
          '${AttachmentRules.safeFileName(a.name)}';
      final String url;
      try {
        url = await storage!.upload(
          path: path,
          bytes: bytes,
          contentType: a.mimeType,
        );
      } on FirebaseException catch (e) {
        throw ChatException(AttachmentRules.uploadError(a.name, e.code));
      }
      uploaded.add(
        MessageAttachment(
          id: attachmentId,
          name: a.name,
          mimeType: a.mimeType,
          sizeBytes: bytes.length,
          storagePath: path,
          downloadUrl: url,
        ),
      );
    }

    // Attachment metadata and the message land together or not at all.
    final batch = _db.batch();
    for (final a in uploaded) {
      batch.set(_db.collection('attachments').doc(a.id), {
        'storagePath': a.storagePath,
        'name': a.name,
        'mimeType': a.mimeType,
        'sizeBytes': a.sizeBytes,
        'uploadedBy': author.uid,
        'channelId': channelId,
        'messageId': messageRef.id,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    batch.set(messageRef, {
      'bodyMd': body,
      'authorId': author.uid,
      'authorName': author.displayName,
      'attachmentIds': [for (final a in uploaded) a.id],
      'attachments': [for (final a in uploaded) a.toMap()],
      'mentionIds': mentionIds.toSet().take(MentionText.maxMentions).toList(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    try {
      await batch.commit();
    } on FirebaseException catch (e) {
      throw ChatException(
        e.code == 'permission-denied'
            ? 'The server refused this message.'
            : "Couldn't send the message (${e.code}). Try again.",
      );
    }
  }

  @override
  Future<void> deleteMessage({
    required String channelId,
    required String messageId,
  }) async {
    try {
      // Attachment files and metadata are removed server-side
      // (onMessageDeleted).
      await _channels
          .doc(channelId)
          .collection('messages')
          .doc(messageId)
          .delete();
    } on FirebaseException catch (e) {
      throw ChatException(
        e.code == 'permission-denied'
            ? 'This message can no longer be deleted.'
            : "Couldn't delete the message (${e.code}). Try again.",
      );
    }
  }

  @override
  Future<void> setChannelArchived(String channelId, bool archived) async {
    try {
      await _channels.doc(channelId).update({'archived': archived});
    } on FirebaseException catch (e) {
      throw ChatException(
        e.code == 'permission-denied'
            ? 'This channel cannot be archived.'
            : "Couldn't update the channel (${e.code}).",
      );
    }
  }

  CollectionReference<Map<String, dynamic>> _reads(String uid) =>
      _db.collection('users').doc(uid).collection('channelReads');

  @override
  Stream<Map<String, DateTime>> watchReadMarks(String uid) =>
      _reads(uid).snapshots().map(
        (snap) => {
          for (final doc in snap.docs)
            if (doc.data()['lastReadAt'] is Timestamp)
              doc.id: (doc.data()['lastReadAt'] as Timestamp).toDate(),
        },
      );

  @override
  Future<void> markRead(String uid, String channelId, DateTime at) =>
      _reads(uid).doc(channelId).set({'lastReadAt': Timestamp.fromDate(at)});

  @override
  Future<DateTime> readBaseline(String uid) async {
    final ref = _db.collection('users').doc(uid);
    final existing = (await ref.get()).data()?['readBaselineAt'];
    if (existing is Timestamp) return existing.toDate();
    final now = DateTime.now();
    await ref.set({
      'readBaselineAt': Timestamp.fromDate(now),
    }, SetOptions(merge: true));
    return now;
  }

  @override
  Stream<int> watchUnreadCount(
    String channelId, {
    required DateTime since,
    required String myUid,
    int cap = 100,
  }) => _channels
      .doc(channelId)
      .collection('messages')
      .where('createdAt', isGreaterThan: Timestamp.fromDate(since))
      .limit(cap)
      .snapshots()
      .map(
        (snap) => snap.docs.where((d) => d.data()['authorId'] != myUid).length,
      );

  @override
  Stream<StandupConfig?> watchStandupConfig(String workspaceId) => _db
      .collection('standupConfig')
      .doc(workspaceId)
      .snapshots()
      .map((doc) => StandupConfig.fromMap(doc.data()));

  @override
  Future<void> saveStandupConfig({
    required String workspaceId,
    required StandupConfig config,
    required ChatAuthor author,
  }) async {
    if (config.enabled && config.days.isEmpty) {
      throw const ChatException('Pick at least one day.');
    }
    try {
      await _db.collection('standupConfig').doc(workspaceId).set({
        ...config.toMap(),
        'updatedBy': author.uid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (e) {
      throw ChatException("Couldn't save the standup settings (${e.code}).");
    }
  }

  @override
  Stream<List<ChatMember>> watchMembers() {
    return _db.collection('users').snapshots().map((snap) {
      final members = <ChatMember>[];
      for (final doc in snap.docs) {
        final name = (doc.data()['displayName'] as String?)?.trim();
        if (name != null && name.isNotEmpty) {
          members.add(ChatMember(uid: doc.id, displayName: name));
        }
      }
      members.sort((a, b) => a.displayName.compareTo(b.displayName));
      return members;
    });
  }

  static int _typeOrder(ChannelType type) => switch (type) {
    ChannelType.general => 0,
    ChannelType.standup => 1,
    ChannelType.custom => 2,
    ChannelType.dm => 3,
  };

  Channel _channelFromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return Channel(
      id: doc.id,
      workspaceId: data['workspaceId'] as String? ?? '',
      name: data['name'] as String? ?? doc.id,
      type: ChannelType.parse(data['type'] as String?),
      createdBy: data['createdBy'] as String?,
      projectId: data['projectId'] as String?,
      projectName: data['projectName'] as String?,
      archived: data['archived'] == true,
      members: [
        for (final m in (data['members'] as List?) ?? const [])
          if (m is String) m,
      ],
      memberNames: {
        for (final e
            in ((data['memberNames'] as Map?) ?? const {}).entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
      },
    );
  }

  ChatMessage _messageFromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    final createdAt = data['createdAt'];
    return ChatMessage(
      id: doc.id,
      bodyMd: data['bodyMd'] as String? ?? '',
      authorId: data['authorId'] as String? ?? '',
      authorName: data['authorName'] as String?,
      // A just-sent message has no server timestamp until the write is acked;
      // show "now" meanwhile (the SDK already orders it as the newest).
      createdAt: createdAt is Timestamp ? createdAt.toDate() : DateTime.now(),
      attachments: [
        for (final raw in (data['attachments'] as List?) ?? const [])
          ?MessageAttachment.fromMap(raw),
      ],
      mentionIds: [
        for (final id in (data['mentionIds'] as List?) ?? const [])
          if (id is String) id,
      ],
      taskRef: TaskRef.fromMap(data['taskRef']),
      boardEvent: BoardEvent.fromMap(data['boardEvent']),
      standup: data['authorId'] == standupBotUid
          ? StandupPost.fromMap(data['standup'])
          : null,
    );
  }
}
