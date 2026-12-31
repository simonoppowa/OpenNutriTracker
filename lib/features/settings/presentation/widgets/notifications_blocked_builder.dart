import 'package:flutter/widgets.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';

/// Tells [builder] whether the phone blocks the app's notifications although
/// they are [enabled] in the app.
///
/// Reads the permission when it appears, when [enabled] turns on and on every
/// return to the app, since the user changes it in the phone settings. Never
/// asks for it.
class NotificationsBlockedBuilder extends StatefulWidget {
  final bool enabled;
  final Widget Function(BuildContext context, bool blocked) builder;

  const NotificationsBlockedBuilder({
    super.key,
    required this.enabled,
    required this.builder,
  });

  @override
  State<NotificationsBlockedBuilder> createState() =>
      _NotificationsBlockedBuilderState();
}

class _NotificationsBlockedBuilderState
    extends State<NotificationsBlockedBuilder> {
  late final AppLifecycleListener _resumeListener;
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    _resumeListener = AppLifecycleListener(onResume: _read);
    _read();
  }

  @override
  void didUpdateWidget(NotificationsBlockedBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled == oldWidget.enabled) return;
    _blocked = false;
    _read();
  }

  @override
  void dispose() {
    _resumeListener.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    if (!widget.enabled) return;
    final blocked = await locator<NotificationService>()
        .areNotificationsBlocked();
    if (!mounted || blocked == _blocked) return;
    setState(() => _blocked = blocked);
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, widget.enabled && _blocked);
}
