import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:mime/mime.dart';

import 'package:sebatpm/core/widgets/person_avatar.dart';
import 'package:sebatpm/features/team/team_repository.dart';

/// Opens the system picker for one image; null when cancelled.
typedef PhotoPicker = Future<NewPhoto?> Function();

/// Image types the storage rules accept for profile pictures.
const _photoTypes = {
  'image/png': 'png',
  'image/jpeg': 'jpg',
  'image/gif': 'gif',
  'image/webp': 'webp',
  'image/heic': 'heic',
  'image/heif': 'heif',
};

Future<NewPhoto?> pickPhotoFromDevice() async {
  final files = await FilePicker.pickFiles(
    type: FileType.image,
    compressionQuality: 80,
  );
  if (files.isEmpty) return null;
  final file = files.first;
  final type = lookupMimeType(file.name);
  final extension = _photoTypes[type];
  if (type == null || extension == null) {
    throw const TeamException('Pick a PNG, JPEG, GIF, WebP or HEIC photo.');
  }
  final bytes = await file.readAsBytes();
  return NewPhoto(bytes: bytes, contentType: type, extension: extension);
}

/// Name and optional photo (T-006). With [join] it is the first screen an
/// invited person sees, and saving lets them in; otherwise it edits the
/// profile from Settings and closes on save.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.uid,
    required this.email,
    required this.repository,
    this.initialName,
    this.initialPhotoUrl,
    this.join = false,
    this.setup = false,
    this.onSignOut,
    this.pickPhoto = pickPhotoFromDevice,
  });

  final String uid;
  final String email;
  final TeamRepository repository;
  final String? initialName;
  final String? initialPhotoUrl;
  final bool join;

  /// First-time setup, shown by the member gate rather than from Settings.
  final bool setup;

  /// Offered while setting up, so a wrong account can back out.
  final Future<void> Function()? onSignOut;

  final PhotoPicker pickPhoto;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final _name = TextEditingController(text: widget.initialName?.trim());
  PhotoChange _photo = const KeepPhoto();
  bool _saving = false;
  String? _error;

  bool get _setup => widget.setup;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _choosePhoto() async {
    try {
      final picked = await widget.pickPhoto();
      if (picked == null || !mounted) return;
      if (picked.bytes.length > maxPhotoBytes) {
        setState(() => _error = 'Pick a photo under 5 MB.');
        return;
      }
      setState(() {
        _photo = picked;
        _error = null;
      });
    } on TeamException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't open that photo.");
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.saveProfile(
        uid: widget.uid,
        email: widget.email,
        displayName: _name.text,
        photo: _photo,
        currentPhotoUrl: widget.initialPhotoUrl,
        join: widget.join,
      );
      if (!mounted) return;
      if (!_setup) Navigator.of(context).maybePop();
    } on TeamException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  ImageProvider? get _preview => switch (_photo) {
    NewPhoto(:final bytes) => MemoryImage(bytes),
    RemovePhoto() => null,
    KeepPhoto() =>
      widget.initialPhotoUrl == null
          ? null
          : NetworkImage(widget.initialPhotoUrl!),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = _preview;
    final hasPhoto = preview != null;
    final canPick = widget.repository.supportsPhotos;
    return Scaffold(
      appBar: AppBar(
        title: Text(_setup ? 'Set up your profile' : 'Edit profile'),
        automaticallyImplyLeading: !_setup,
        actions: [
          if (_setup && widget.onSignOut != null)
            TextButton(
              onPressed: _saving ? null : widget.onSignOut,
              child: const Text('Sign out'),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (_setup) ...[
              Text(
                'Welcome to SebatPM',
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Choose the name your team sees. A photo is optional.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
            ],
            Center(
              child: GestureDetector(
                onTap: canPick && !_saving ? _choosePhoto : null,
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _name,
                  builder: (context, value, _) => hasPhoto
                      ? CircleAvatar(
                          key: const Key('profile-photo'),
                          radius: 48,
                          backgroundImage: preview,
                        )
                      : PersonAvatar(
                          key: const Key('profile-photo'),
                          uid: widget.uid,
                          name: value.text,
                          radius: 48,
                          photoUrl: '',
                        ),
                ),
              ),
            ),
            if (canPick) ...[
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  TextButton.icon(
                    key: const Key('profile-choose-photo'),
                    onPressed: _saving ? null : _choosePhoto,
                    icon: const Icon(Icons.photo_outlined),
                    label: Text(hasPhoto ? 'Change photo' : 'Add photo'),
                  ),
                  if (hasPhoto)
                    TextButton.icon(
                      key: const Key('profile-remove-photo'),
                      onPressed: _saving
                          ? null
                          : () => setState(() => _photo = const RemovePhoto()),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Remove'),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              key: const Key('profile-name'),
              controller: _name,
              enabled: !_saving,
              maxLength: maxDisplayNameLength,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Display name',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 4),
            Text(widget.email, style: theme.textTheme.bodySmall),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                key: const Key('profile-error'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 24),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _name,
              builder: (context, value, _) => FilledButton(
                key: const Key('profile-save'),
                onPressed: _saving || value.text.trim().isEmpty ? null : _save,
                child: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(widget.join ? 'Join SebatPM' : 'Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
