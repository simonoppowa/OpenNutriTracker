import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

/// Stands in for the native side of flutter_local_notifications, so a real
/// `NotificationService` can run in a unit test.
///
/// It keeps pending notifications by id, the way the plugin does: a
/// `zonedSchedule` with an id that is already pending replaces it (the
/// alarm's `PendingIntent` is keyed by that id, and the plugin's cache drops
/// the old entry), and a failed one leaves what was pending untouched.
class FakeNotificationPlatform {
  static const _notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  static const _timezone = MethodChannel('flutter_timezone');

  /// What would fire: the arguments of each pending schedule, by id.
  final pending = <int, Map<Object?, Object?>>{};

  /// What the system answers when asked for the notification permission.
  bool permissionGranted = true;

  /// How often the app asked for the notification permission.
  int permissionRequests = 0;

  /// What the system answers when asked whether notifications are allowed;
  /// [permissionGranted] unless set. Runs per question, so it can also fail.
  bool? Function()? permissionCheck;

  /// Whether iOS delivers quietly, which it can without being asked.
  bool provisional = false;

  /// When set, the next `zonedSchedule` fails, as a platform error would.
  bool failNextSchedule = false;

  /// When set, the next `cancel` fails and what was pending stays.
  bool failNextCancel = false;

  /// When set, the next query for pending notifications fails.
  bool failNextPendingQuery = false;

  /// Every call that sets, cancels or asks for notifications, in order.
  final calls = <String>[];

  /// Which of the coming [calls], counted from 0, fail.
  bool Function(int call) failCall = (_) => false;

  /// The zone the phone is in.
  String timeZone = 'Europe/Berlin';

  /// When false, asking for the phone's zone fails.
  bool timeZoneReadable = true;

  /// How often the app asked for the phone's zone.
  int timeZoneReads = 0;

  /// The times of day at which a daily reminder fires on [day], given only
  /// what is pending. Repeating ones follow the plugin's native code, which
  /// ignores the date they were scheduled with.
  List<String> remindersOn(DateTime day) => [
    for (final MapEntry(key: id, value: arguments) in pending.entries)
      if (id != 1) // the fasting notification
        if (_firesOn(arguments, day))
          (arguments['scheduledDateTime']! as String).substring(11, 16),
  ];

  static bool _firesOn(Map<Object?, Object?> arguments, DateTime day) {
    final at = DateTime.parse(
      (arguments['scheduledDateTime']! as String).substring(0, 19),
    );
    final repeats = arguments['matchDateTimeComponents'] as int?;
    if (repeats == DateTimeComponents.time.index) return true;
    if (repeats == DateTimeComponents.dayOfWeekAndTime.index) {
      return at.weekday == day.weekday;
    }
    return at.year == day.year && at.month == day.month && at.day == day.day;
  }

  bool? _checkPermission() {
    final check = permissionCheck;
    return check == null ? permissionGranted : check();
  }

  TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void install({TargetPlatform platform = TargetPlatform.android}) {
    debugDefaultTargetPlatformOverride = platform;
    FlutterLocalNotificationsPlatform.instance = platform == TargetPlatform.iOS
        ? IOSFlutterLocalNotificationsPlugin()
        : AndroidFlutterLocalNotificationsPlugin();
    _messenger.setMockMethodCallHandler(_timezone, (_) async {
      timeZoneReads++;
      if (!timeZoneReadable) throw PlatformException(code: 'unavailable');
      return <String, Object>{'identifier': timeZone};
    });
    _messenger.setMockMethodCallHandler(_notifications, (call) async {
      if (call.method != 'initialize') {
        calls.add(call.method);
        if (failCall(calls.length - 1)) {
          throw PlatformException(code: 'unavailable');
        }
      }
      switch (call.method) {
        case 'requestNotificationsPermission':
        case 'requestPermissions': // iOS
          permissionRequests++;
          return permissionGranted;
        case 'areNotificationsEnabled':
          return _checkPermission();
        case 'checkPermissions': // iOS
          final allowed = _checkPermission();
          if (allowed == null) return null;
          return {'isEnabled': allowed, 'isProvisionalEnabled': provisional};
        case 'zonedSchedule':
          if (failNextSchedule) {
            failNextSchedule = false;
            throw PlatformException(code: 'schedule_failed');
          }
          final arguments = call.arguments as Map<Object?, Object?>;
          pending[arguments['id']! as int] = arguments;
        case 'cancel':
          if (failNextCancel) {
            failNextCancel = false;
            throw PlatformException(code: 'cancel_failed');
          }
          // Android sends a map, iOS the bare id.
          final arguments = call.arguments;
          pending.remove(arguments is Map ? arguments['id'] : arguments);
        case 'cancelAll':
          pending.clear();
        case 'pendingNotificationRequests':
          if (failNextPendingQuery) {
            failNextPendingQuery = false;
            throw PlatformException(code: 'query_failed');
          }
          return [
            for (final arguments in pending.values)
              {
                'id': arguments['id'],
                'title': arguments['title'],
                'body': arguments['body'],
                'payload': arguments['payload'],
              },
          ];
      }
      return true;
    });
  }

  void uninstall() {
    _messenger.setMockMethodCallHandler(_timezone, null);
    _messenger.setMockMethodCallHandler(_notifications, null);
    debugDefaultTargetPlatformOverride = null;
    tz.setLocalLocation(tz.UTC);
  }
}
