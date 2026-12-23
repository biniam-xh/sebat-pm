import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:mime/mime.dart';

import 'package:sebatpm/features/chat/data/chat_models.dart';

/// Uploads attachment bytes and returns a download URL (T-022).
abstract class AttachmentStorage {
  Future<String> upload({
    required String path,
    required Uint8List bytes,
    required String contentType,
  });
}

class FirebaseAttachmentStorage implements AttachmentStorage {
  FirebaseAttachmentStorage(this._storage);

  final FirebaseStorage _storage;

  @override
  Future<String> upload({
    required String path,
    required Uint8List bytes,
    required String contentType,
  }) async {
    final ref = _storage.ref(path);
    await ref.putData(bytes, SettableMetadata(contentType: contentType));
    return ref.getDownloadURL();
  }
}

/// Opens the system picker and maps picked files to [PendingAttachment]s.
/// Validation happens in the composer so it can report every rejected file.
Future<List<PendingAttachment>> pickAttachmentsFromDevice() async {
  final files = await FilePicker.pickFiles();
  final picked = <PendingAttachment>[];
  for (final file in files) {
    final mimeType =
        lookupMimeType(file.name) ?? 'application/octet-stream';
    final size = await file.length() ?? 0;
    picked.add(
      PendingAttachment(
        name: file.name,
        mimeType: mimeType,
        sizeBytes: size,
        readBytes: file.readAsBytes,
      ),
    );
  }
  return picked;
}
