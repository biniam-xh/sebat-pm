import 'package:flutter/widgets.dart';

/// A team member's current name and photo (T-006), by uid.
class PersonProfile {
  const PersonProfile({
    required this.uid,
    required this.displayName,
    this.photoUrl,
  });

  final String uid;
  final String displayName;
  final String? photoUrl;
}

/// Current profiles of the team, so avatars show photos and messages show
/// the name people chose, without every screen loading them itself.
class PeopleScope extends InheritedWidget {
  const PeopleScope({super.key, required this.people, required super.child});

  final Map<String, PersonProfile> people;

  static PersonProfile? profileOf(BuildContext context, String uid) =>
      context.dependOnInheritedWidgetOfExactType<PeopleScope>()?.people[uid];

  @override
  bool updateShouldNotify(PeopleScope oldWidget) => people != oldWidget.people;
}
