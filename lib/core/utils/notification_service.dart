import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:logging/logging.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

/// #312: Service for scheduling daily meal reminder notifications.
class NotificationService {
  static const int _dailyReminderId = 0;
  static const int _fastingCompleteId = 1;
  // Channel IDs are stable, locale-independent handles the OS keys each
  // channel by — they must never be translated. The user-facing channel
  // name and description are passed in localized by the caller (see
  // scheduleDailyReminder / scheduleFastingComplete), since they surface in
  // the system notification settings.
  static const String _channelId = 'daily_reminder';
  static const String _fastingChannelId = 'fasting_complete';

  final _log = Logger('NotificationService');
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  /// Initializes the plugin. Must be called before any other method.
  Future<void> initialize() async {
    if (_initialized) return;
    tz.initializeTimeZones();
    final timeZone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(timeZone.identifier));

    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _plugin.initialize(settings: initSettings);
    _initialized = true;
    _log.fine('NotificationService initialized');
  }

  /// Requests the OS notification permission (Android 13+ / iOS).
  Future<bool> requestPermission() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      final granted = await android.requestNotificationsPermission();
      return granted ?? false;
    }
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      final granted = await ios.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return granted ?? false;
    }
    return false;
  }

  /// Schedules a daily recurring notification at [hour]:[minute], replacing
  /// the one already pending.
  ///
  /// Deliberately no cancel first (#1389): if `zonedSchedule` then failed,
  /// the user would be left with no reminder while the setting still read
  /// on. Scheduling under the same id replaces the pending one on both
  /// platforms. On Android the alarm's `PendingIntent` is keyed by the id
  /// (`getBroadcast` with `FLAG_UPDATE_CURRENT`, and `AlarmManager` drops an
  /// earlier alarm for an equal intent), and the plugin's cache of scheduled
  /// notifications only swaps the old entry for the new one once the alarm
  /// is set. On iOS the plugin adds a `UNNotificationRequest` whose
  /// identifier is the id, and a request matching a pending one replaces it.
  Future<void> scheduleDailyReminder({
    required int hour,
    required int minute,
    required String title,
    required String body,
    required String channelName,
    required String channelDescription,
  }) async {
    await _ensureInitialized();

    final androidDetails = AndroidNotificationDetails(
      _channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    );
    const iosDetails = DarwinNotificationDetails();
    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    final scheduledDate = computeNextOccurrence(
      tz.TZDateTime.now(tz.local),
      hour,
      minute,
    );

    await _plugin.zonedSchedule(
      id: _dailyReminderId,
      title: title,
      body: body,
      scheduledDate: scheduledDate,
      notificationDetails: details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
    _log.fine('Daily reminder scheduled at $hour:$minute');
  }

  /// Cancels any pending daily reminder.
  Future<void> cancelDailyReminder() async {
    await _ensureInitialized();
    await _plugin.cancel(id: _dailyReminderId);
    _log.fine('Daily reminder cancelled');
  }

  /// Whether the OS holds a daily reminder right now.
  Future<bool> isDailyReminderPending() async {
    await _ensureInitialized();
    final pending = await _plugin.pendingNotificationRequests();
    return pending.any((request) => request.id == _dailyReminderId);
  }

  /// Schedules a one-shot notification for the moment a fasting session is
  /// expected to reach its target. The OS owns delivery from here, so the
  /// app doesn't need to be running. Calling this twice replaces the
  /// previously-scheduled ping. [sessionId] goes along as the payload, for
  /// [cancelFastingCompleteOf].
  Future<void> scheduleFastingComplete({
    required String sessionId,
    required DateTime when,
    required String title,
    required String body,
    required String channelName,
    required String channelDescription,
  }) async {
    await _ensureInitialized();
    await _plugin.cancel(id: _fastingCompleteId);

    final scheduled = tz.TZDateTime.from(when, tz.local);
    final androidDetails = AndroidNotificationDetails(
      _fastingChannelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    );
    const iosDetails = DarwinNotificationDetails();
    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _plugin.zonedSchedule(
      id: _fastingCompleteId,
      title: title,
      body: body,
      scheduledDate: scheduled,
      notificationDetails: details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: sessionId,
    );
    _log.fine('Fasting-complete notification scheduled for $scheduled');
  }

  /// Cancels any pending fasting-complete notification.
  Future<void> cancelFastingComplete() async {
    await _ensureInitialized();
    await _plugin.cancel(id: _fastingCompleteId);
    _log.fine('Fasting-complete notification cancelled');
  }

  /// Cancels the pending fasting-complete notification if it was scheduled
  /// for one of [sessionIds]. Every profile shares the one notification, so
  /// without the check another profile's fast could lose its ping.
  Future<void> cancelFastingCompleteOf(Set<String> sessionIds) async {
    await _ensureInitialized();
    final pending = await _plugin.pendingNotificationRequests();
    final isTheirs = pending.any(
      (request) =>
          request.id == _fastingCompleteId &&
          sessionIds.contains(request.payload),
    );
    if (isTheirs) await cancelFastingComplete();
  }

  /// Cancels every notification this app has scheduled.
  ///
  /// For the delete-all path, which must not leave an alarm behind that
  /// outlives the record of it. Deliberately not a list of the ids above: a
  /// notification added later would not be on such a list, and the omission
  /// would surface as a ping on a stranger's phone weeks afterwards rather
  /// than as anything a test or a reviewer would catch. `cancelAll` reaches
  /// only this app's own notifications.
  Future<void> cancelAllScheduled() async {
    await _ensureInitialized();
    await _plugin.cancelAll();
    _log.fine('All scheduled notifications cancelled');
  }

  Future<void> _ensureInitialized() async {
    if (!_initialized) await initialize();
  }

  /// Returns the next [tz.TZDateTime] at [hour]:[minute] in the same location
  /// as [now]. If today's slot has already passed (or matches `now` exactly),
  /// rolls forward to the next day. Pure function — extracted from
  /// [scheduleDailyReminder] so it can be unit-tested across timezones / DST
  /// transitions without touching the notification plugin.
  ///
  /// The plugin repeats the reminder at the hour and minute of the result, so
  /// those have to be the ones asked for. Hence calendar days, not 24 hours,
  /// and no day on which the clocks skip that time: [tz.TZDateTime] would
  /// move it by the length of the gap. The day after such a day has it.
  static tz.TZDateTime computeNextOccurrence(
    tz.TZDateTime now,
    int hour,
    int minute,
  ) {
    tz.TZDateTime slot(int daysAhead) => tz.TZDateTime(
      now.location,
      now.year,
      now.month,
      now.day + daysAhead,
      hour,
      minute,
    );
    for (var daysAhead = 0; daysAhead < 2; daysAhead++) {
      final scheduled = slot(daysAhead);
      final exists = scheduled.hour == hour && scheduled.minute == minute;
      if (exists && scheduled.isAfter(now)) return scheduled;
    }
    return slot(2);
  }
}
