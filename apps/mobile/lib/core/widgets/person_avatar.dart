import 'package:flutter/material.dart';

import 'package:sebatpm/core/widgets/people_scope.dart';

/// Round initial avatar with a colour fixed per person, so members are easy
/// to tell apart. The colour comes from the uid (not the name), so it is the
/// same on every device and does not change when someone renames themselves.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    super.key,
    required this.uid,
    required this.name,
    this.radius = 16,
    this.photoUrl,
  });

  final String uid;
  final String name;
  final double radius;

  /// Shown instead of the initial when set; otherwise the photo comes from
  /// the member's profile (T-006) when a [PeopleScope] knows it.
  final String? photoUrl;

  /// Dark enough for white initials to stay readable.
  static const palette = <Color>[
    Color(0xFF1565C0), // blue
    Color(0xFF2E7D32), // green
    Color(0xFFC62828), // red
    Color(0xFF6A1B9A), // purple
    Color(0xFFE65100), // orange
    Color(0xFF00695C), // teal
    Color(0xFF283593), // indigo
    Color(0xFFAD1457), // pink
    Color(0xFF4E342E), // brown
    Color(0xFF00838F), // cyan
  ];

  /// Stable across runs and platforms (String.hashCode is not guaranteed to be).
  static Color colorFor(String uid) {
    var hash = 0;
    for (final unit in uid.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return palette[hash % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final initial = trimmed.isEmpty
        ? '?'
        : trimmed.characters.first.toUpperCase();
    final photo = photoUrl ?? PeopleScope.profileOf(context, uid)?.photoUrl;
    return CircleAvatar(
      radius: radius,
      backgroundColor: colorFor(uid),
      foregroundColor: Colors.white,
      foregroundImage: photo == null || photo.isEmpty
          ? null
          : NetworkImage(photo),
      onForegroundImageError: photo == null || photo.isEmpty ? null : (_, _) {},
      child: Text(initial),
    );
  }
}
