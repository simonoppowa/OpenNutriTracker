import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:logging/logging.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

/// When the daily reminder rings and what it says, already localized.
typedef DailyReminder = ({
  int hour,
  int minute,
  String title,
  String body,
  String channelName,
  String channelDescription,
});

/// #312: Service for scheduling daily meal reminder notifications.
class NotificationService {
  static const int _dailyReminderId = 0;
  static const int _fastingCompleteId = 1;

  /// How many weeks ahead a skipped day's own weekday is set one by one, see
  /// [scheduleDailyReminderWithout]. Far below the 64 notifications iOS keeps
  /// pending for an app: 6 weekly ones, these and the fasting one.
  static const int _skippedWeekdayWeeks = 8;

  /// Ids 11 to 17, by [DateTime.weekday].
  static int _weekdayReminderId(int weekday) => 10 + weekday;

  /// Ids 21 to 28, by weeks after the skipped day.
  static int _laterWeekReminderId(int week) => 20 + week;

  /// Whether [id] is one that [scheduleDailyReminderWithout] sets.
  static bool _isSkipDayReminder(int id) =>
      (id >= _weekdayReminderId(DateTime.monday) &&
          id <= _weekdayReminderId(DateTime.sunday)) ||
      (id >= _laterWeekReminderId(1) &&
          id <= _laterWeekReminderId(_skippedWeekdayWeeks));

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

  /// The phone's time zone when it was last read.
  String? _timeZone;

  /// The zone every pending daily reminder was set in. Null while that is
  /// unknown, such as after a failure half-way.
  String? _reminderTimeZone;

  /// Initializes the plugin. Must be called before any other method.
  Future<void> initialize() async {
    if (_initialized) return;
    tz.initializeTimeZones();
    await _readTimeZone();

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

  /// Whether the phone keeps this app's notifications from showing. Only
  /// reads the permission, never asks for it. False as well when it cannot be
  /// read.
  Future<bool> areNotificationsBlocked() async {
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        return await android.areNotificationsEnabled() == false;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      final permissions = await ios?.checkPermissions();
      return permissions != null &&
          !permissions.isEnabled &&
          !permissions.isProvisionalEnabled;
    } catch (error, stackTrace) {
      _log.warning(
        'Could not read the notification permission',
        error,
        stackTrace,
      );
      return false;
    }
  }

  /// Schedules [reminder] for every day, replacing the one already pending.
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
  Future<void> scheduleDailyReminder(DailyReminder reminder) async {
    await _ensureInitialized();
    await _followTimeZone();
    _reminderTimeZone = null;
    await _putReminder(
      id: _dailyReminderId,
      at: computeNextOccurrence(
        tz.TZDateTime.now(tz.local),
        reminder.hour,
        reminder.minute,
      ),
      repeats: DateTimeComponents.time,
      reminder: reminder,
    );
    // The reminder is set for every day now. Leftovers of a skipped day would
    // only double it, so failing to clear them is not a failed schedule.
    try {
      await _cancelSkipDayReminders();
      _reminderTimeZone = _timeZone;
    } catch (error, stackTrace) {
      _log.warning(
        'Could not clear the reminders of a skipped day',
        error,
        stackTrace,
      );
    }
    _log.fine(
      'Daily reminder scheduled at ${reminder.hour}:${reminder.minute}',
    );
  }

  /// Replaces the daily reminder with one that leaves out [day], the day of
  /// the next reminder, and comes back on every day after it without the app
  /// being opened again (#538).
  ///
  /// The daily reminder cannot be told to start a day later: with
  /// [DateTimeComponents.time] both platforms drop the date they are given
  /// (Android's `getNextFireDateMatchingDateTimeComponents` starts over from
  /// today, iOS builds its trigger from the hour and minute alone). A single
  /// reminder for tomorrow would end the series. So the other six weekdays
  /// each get a weekly reminder, which never ends, and the weekday of [day]
  /// gets single ones for the next [_skippedWeekdayWeeks] weeks.
  ///
  /// The daily reminder goes last. If a call fails before that, days may be
  /// covered twice but none is lost; the caller then schedules the daily
  /// reminder, which clears these.
  Future<void> scheduleDailyReminderWithout(
    DateTime day,
    DailyReminder reminder,
  ) async {
    await _ensureInitialized();
    await _followTimeZone();
    _reminderTimeZone = null;

    Future<void> put(int id, int daysLater, {DateTimeComponents? repeats}) =>
        _putReminder(
          id: id,
          at: tz.TZDateTime(
            tz.local,
            day.year,
            day.month,
            day.day + daysLater,
            reminder.hour,
            reminder.minute,
          ),
          repeats: repeats,
          reminder: reminder,
        );

    for (var i = 1; i < DateTime.daysPerWeek; i++) {
      await put(
        _weekdayReminderId(DateTime(day.year, day.month, day.day + i).weekday),
        i,
        repeats: DateTimeComponents.dayOfWeekAndTime,
      );
    }
    for (var week = 1; week <= _skippedWeekdayWeeks; week++) {
      await put(_laterWeekReminderId(week), week * DateTime.daysPerWeek);
    }
    // Still set if an earlier day was the last one skipped.
    await _plugin.cancel(id: _weekdayReminderId(day.weekday));
    await _plugin.cancel(id: _dailyReminderId);
    _reminderTimeZone = _timeZone;
    _log.fine(
      'Daily reminder scheduled at ${reminder.hour}:${reminder.minute}, '
      'without $day',
    );
  }

  Future<void> _putReminder({
    required int id,
    required tz.TZDateTime at,
    required DateTimeComponents? repeats,
    required DailyReminder reminder,
  }) => _plugin.zonedSchedule(
    id: id,
    title: reminder.title,
    body: reminder.body,
    scheduledDate: at,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        reminder.channelName,
        channelDescription: reminder.channelDescription,
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        // The daily reminder replaces its own older one in the shade. Those
        // with an id each would pile up there, so they go after a day.
        timeoutAfter: id == _dailyReminderId
            ? null
            : const Duration(days: 1).inMilliseconds,
      ),
      iOS: const DarwinNotificationDetails(),
    ),
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    matchDateTimeComponents: repeats,
  );

  Future<void> _readTimeZone() async {
    final timeZone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(timeZone.identifier));
    _timeZone = timeZone.identifier;
  }

  /// Reads the phone's time zone again, which may have changed since
  /// [initialize]. If it cannot be read the last known one stays.
  Future<void> _followTimeZone() async {
    try {
      await _readTimeZone();
    } catch (error, stackTrace) {
      _log.warning('Could not read the time zone', error, stackTrace);
    }
  }

  /// Whether the daily reminder was last set in the time zone the phone is in
  /// now. Compares names, not offsets: a clock change within a zone is the
  /// OS's to follow, and two zones can share an offset for part of the year.
  /// False as well if setting it failed. Throws if the zone cannot be read.
  Future<bool> isDailyReminderInTimeZone() async {
    await _ensureInitialized();
    await _readTimeZone();
    return _reminderTimeZone == _timeZone;
  }

  /// Cancels the daily reminder in whichever form it is pending.
  Future<void> cancelDailyReminder() async {
    await _ensureInitialized();
    _reminderTimeZone = null;
    await _plugin.cancel(id: _dailyReminderId);
    await _cancelSkipDayReminders();
    _log.fine('Daily reminder cancelled');
  }

  /// Cancels what [scheduleDailyReminderWithout] set, if any of it is
  /// pending.
  Future<void> _cancelSkipDayReminders() async {
    for (final request in await _plugin.pendingNotificationRequests()) {
      if (_isSkipDayReminder(request.id)) await _plugin.cancel(id: request.id);
    }
  }

  /// Whether the OS holds a daily reminder right now, in either form.
  Future<bool> isDailyReminderPending() async {
    await _ensureInitialized();
    final pending = await _plugin.pendingNotificationRequests();
    return pending.any(
      (request) =>
          request.id == _dailyReminderId || _isSkipDayReminder(request.id),
    );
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
