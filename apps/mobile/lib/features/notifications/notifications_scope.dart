import 'package:flutter/widgets.dart';

import 'package:sebatpm/features/notifications/push_registrar.dart';

/// Gives the shell the push registrar so sign-out can unregister the device.
class NotificationsScope extends InheritedWidget {
  const NotificationsScope({
    super.key,
    required this.registrar,
    required super.child,
  });

  final PushRegistrar registrar;

  static PushRegistrar? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<NotificationsScope>()
      ?.registrar;

  @override
  bool updateShouldNotify(NotificationsScope oldWidget) =>
      registrar != oldWidget.registrar;
}
