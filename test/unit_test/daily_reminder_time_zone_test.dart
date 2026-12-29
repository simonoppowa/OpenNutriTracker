import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../helpers/fake_notification_platform.dart';

// The OS keeps the reminder in the time zone it was set in. After travelling
// it has to be set again, or it rings at the old zone's time.

class _Config implements ConfigRepository {
  bool enabled = true;
  bool skips = false;

  /// Whether the boxes are closed, as they are half-way a profile switch.
  bool closed = false;

  @override
  Future<ConfigEntity> getConfig() async {
    if (closed) throw StateError('box is closed');
    return ConfigEntity(
      true,
      true,
      false,
      AppThemeEntity.system,
      notificationsEnabled: enabled,
      notificationHour: 20,
      notificationMinute: 0,
      reminderSkipsLoggedDays: skips,
    );
  }

  @override
  Future<void> setNotificationsEnabled(bool value) async => enabled = value;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _it = Locale('it');

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  late FakeNotificationPlatform platform;
  late _Config config;
  late NotificationService notifications;
  late DailyReminderScheduler scheduler;
  late DateTime now;

  /// When the active profile's food was logged.
  late List<DateTime> food;

  final today = DateTime(2035, 6, 13);
  DateTime at(int offset, [int hour = 0]) =>
      DateTime(today.year, today.month, today.day + offset, hour);

  void sendToBackgroundAndBack() {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
  }

  Future<void> settle() => pumpEventQueue(times: 200);

  Future<void> resume() {
    sendToBackgroundAndBack();
    return settle();
  }

  /// What start-up does.
  Future<void> startApp() async {
    unawaited(scheduler.refresh(locale: _it));
    scheduler.watchAppResumes();
    await settle();
    platform.calls.clear();
  }

  Set<Object?> zones() => {
    for (final reminder in platform.pending.values) reminder['timeZoneName'],
  };

  setUp(() {
    platform = FakeNotificationPlatform()..install();
    config = _Config();
    food = [];
    now = at(0, 12);
    notifications = NotificationService();
    scheduler = DailyReminderScheduler(
      config,
      notifications,
      hasFoodOn: (day, dayStartMinutes) async => food.any(
        (moment) => DayBoundaryCalc.isMomentInLogicalDayMinutes(
          day,
          moment,
          dayStartMinutes,
        ),
      ),
      clock: () => now,
    );
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
  tearDown(() {
    scheduler.dispose();
    platform.uninstall();
  });

  for (final target in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final skips in [false, true]) {
      group('on ${target.name}, skipping logged days ${skips ? 'on' : 'off'}, '
          'back in the app', () {
        setUp(() {
          platform.install(platform: target);
          config.skips = skips;
        });

        test('in another zone: the same time there', () async {
          await startApp();
          expect(zones(), {'Europe/Berlin'});

          platform.timeZone = 'Asia/Tokyo';
          await resume();

          expect(zones(), {'Asia/Tokyo'});
          expect(platform.pending.keys, [0]);
          expect(platform.remindersOn(at(1)), ['20:00']);
          expect(
            platform.pending[0]!['title'],
            lookupS(_it).notificationsDailyReminderTitle,
          );
        });

        test('in the same zone: nothing is scheduled', () async {
          await startApp();
          await resume();
          await resume();

          expect(platform.calls, isEmpty);
        });

        test('after a clock change in the same zone: nothing is '
            'scheduled', () async {
          now = DateTime(2035, 3, 24, 12);
          await startApp();

          now = DateTime(2035, 3, 26, 12);
          await resume();

          expect(platform.calls, isEmpty);
          // The zone's name goes along, so the OS follows the change itself.
          expect(zones(), {'Europe/Berlin'});
        });
      });
    }
  }

  test('a zone with the same offset but its own clock changes counts as '
      'another one', () async {
    await startApp();
    platform.timeZone = 'Africa/Johannesburg';
    await resume();

    expect(zones(), {'Africa/Johannesburg'});
  });

  test('there and back again', () async {
    await startApp();
    platform.timeZone = 'Asia/Tokyo';
    await resume();
    expect(zones(), {'Asia/Tokyo'});
    platform.timeZone = 'Europe/Berlin';
    await resume();

    expect(zones(), {'Europe/Berlin'});
  });

  test('a logged day stays skipped in the new zone', () async {
    config.skips = true;
    food = [at(0, 9)];
    await startApp();
    expect(platform.pending, hasLength(14));

    platform.timeZone = 'Asia/Tokyo';
    await resume();

    expect(zones(), {'Asia/Tokyo'});
    expect(platform.pending, hasLength(14));
    expect(platform.remindersOn(at(0)), isEmpty);
    for (var i = 1; i <= 56; i++) {
      expect(platform.remindersOn(at(i)), ['20:00'], reason: 'day $i');
    }
  });

  test('with the reminder off, nothing is set or asked', () async {
    config.enabled = false;
    await startApp();
    final reads = platform.timeZoneReads;

    platform.timeZone = 'Asia/Tokyo';
    await resume();

    expect(platform.calls, isEmpty);
    expect(platform.pending, isEmpty);
    expect(platform.timeZoneReads, reads);
  });

  test('without the permission the user is not asked for it', () async {
    platform.permissionGranted = false;
    await startApp();

    platform.timeZone = 'Asia/Tokyo';
    await resume();

    expect(platform.permissionRequests, 0);
    // Right in case the permission is given later.
    expect(zones(), {'Asia/Tokyo'});
  });

  test('two returns in a row schedule once', () async {
    await startApp();
    platform.timeZone = 'Asia/Tokyo';
    sendToBackgroundAndBack();
    sendToBackgroundAndBack();
    await settle();

    expect(platform.calls.where((call) => call == 'zonedSchedule'), [
      'zonedSchedule',
    ]);
    expect(zones(), {'Asia/Tokyo'});
  });

  group('is tried again on the next return', () {
    late List<LogRecord> warnings;
    setUp(() {
      warnings = [];
      final records = Logger.root.onRecord.listen((record) {
        if (record.level >= Level.WARNING) warnings.add(record);
      });
      addTearDown(records.cancel);
    });

    test('when the zone cannot be read', () async {
      await startApp();
      platform
        ..timeZone = 'Asia/Tokyo'
        ..timeZoneReadable = false;
      await resume();

      expect(platform.calls, isEmpty);
      expect(zones(), {'Europe/Berlin'});
      expect(warnings, hasLength(1));

      platform.timeZoneReadable = true;
      await resume();
      expect(zones(), {'Asia/Tokyo'});
    });

    test('when the zone is one the app does not know', () async {
      await startApp();
      platform.timeZone = 'Mars/Olympus_Mons';
      await resume();
      expect(platform.calls, isEmpty);
      expect(zones(), {'Europe/Berlin'});

      platform.timeZone = 'Asia/Tokyo';
      await resume();
      expect(zones(), {'Asia/Tokyo'});
    });

    test('when scheduling fails', () async {
      await startApp();
      platform
        ..timeZone = 'Asia/Tokyo'
        ..failNextSchedule = true;
      await resume();
      expect(zones(), {'Europe/Berlin'}, reason: 'the old one stays');
      expect(warnings, hasLength(1));

      await resume();
      expect(zones(), {'Asia/Tokyo'});

      platform.calls.clear();
      await resume();
      expect(platform.calls, isEmpty);
    });

    test('when scheduling failed at start-up', () async {
      platform.failNextSchedule = true;
      await startApp();
      expect(platform.pending, isEmpty);

      await resume();
      expect(zones(), {'Europe/Berlin'});
    });

    test('when reminders of a skipped day are left in the old zone', () async {
      config.skips = true;
      food = [at(0, 9)];
      await startApp();

      food.clear();
      platform
        ..timeZone = 'Asia/Tokyo'
        ..failNextPendingQuery = true;
      await resume();
      expect(zones(), {'Asia/Tokyo', 'Europe/Berlin'});

      await resume();
      expect(zones(), {'Asia/Tokyo'});
      expect(platform.pending.keys, [0]);
    });

    test('when a profile switch has the boxes closed', () async {
      await startApp();
      platform.timeZone = 'Asia/Tokyo';
      config.closed = true;
      await resume();
      expect(platform.calls, isEmpty);
      expect(warnings, hasLength(1));

      config.closed = false;
      await resume();
      expect(zones(), {'Asia/Tokyo'});
    });
  });

  test("a profile switch during the return ends on the new profile's food, "
      'in the new zone', () async {
    config.skips = true;
    food = [at(0, 9)];
    await startApp();

    platform.timeZone = 'Asia/Tokyo';
    sendToBackgroundAndBack();
    food = [];
    scheduler.foodChanged();
    await settle();

    expect(zones(), {'Asia/Tokyo'});
    expect(platform.pending.keys, [0]);
  });

  test('turning the reminder off during the return leaves none', () async {
    await startApp();
    platform.timeZone = 'Asia/Tokyo';
    sendToBackgroundAndBack();
    await scheduler.setEnabled(false, locale: _it);
    await settle();

    expect(platform.pending, isEmpty);
  });

  test('the fasting alarm keeps its moment and is not set again', () async {
    await startApp();
    await notifications.scheduleFastingComplete(
      sessionId: 'fast',
      when: DateTime.utc(2035, 6, 13, 18),
      title: 'title',
      body: 'body',
      channelName: 'name',
      channelDescription: 'description',
    );
    final alarm = platform.pending[1]!;
    // One moment: a time with its zone, and no repeat by time of day.
    expect(alarm['scheduledDateTime'], startsWith('2035-06-13T20:00:00'));
    expect(alarm['timeZoneName'], 'Europe/Berlin');
    expect(alarm['matchDateTimeComponents'], isNull);

    platform.timeZone = 'Asia/Tokyo';
    await resume();

    expect(platform.pending[0]!['timeZoneName'], 'Asia/Tokyo');
    expect(platform.pending[1], same(alarm));
  });
}
