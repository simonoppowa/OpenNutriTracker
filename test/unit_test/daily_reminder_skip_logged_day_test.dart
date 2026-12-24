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

// #538: the daily reminder is left out on a day that already has food logged.
// What must never happen is losing a later day: someone who logs once and
// then does not open the app is still reminded.

class _Config implements ConfigRepository {
  bool enabled = true;
  bool skips = true;
  int hour = 20;
  int minute = 0;
  int dayStartHours = 0;

  /// When set, the next save of the skip setting fails.
  bool failSavingSkips = false;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    notificationsEnabled: enabled,
    notificationHour: hour,
    notificationMinute: minute,
    reminderSkipsLoggedDays: skips,
    dayStartOffsetHours: dayStartHours,
  );

  @override
  Future<void> setNotificationsEnabled(bool value) async => enabled = value;

  @override
  Future<void> setNotificationTime(int newHour, int newMinute) async {
    hour = newHour;
    minute = newMinute;
  }

  @override
  Future<void> setReminderSkipsLoggedDays(bool value) async {
    if (failSavingSkips) throw StateError('config write failed');
    skips = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _en = Locale('en');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeNotificationPlatform platform;
  late _Config config;

  /// When the active profile's food was logged.
  late List<DateTime> food;
  late int foodReads;
  late DateTime now;
  late DailyReminderScheduler scheduler;

  // A Wednesday far enough ahead that the plugin takes every date in it as
  // future, whenever the test runs.
  final today = DateTime(2035, 6, 13);
  DateTime day(int offset) =>
      DateTime(today.year, today.month, today.day + offset);
  DateTime at(int offset, int hour, [int minute = 0]) =>
      DateTime(today.year, today.month, today.day + offset, hour, minute);

  DailyReminderScheduler newScheduler() => DailyReminderScheduler(
    config,
    NotificationService(),
    hasFoodOn: (day, dayStartMinutes) async {
      foodReads++;
      return food.any(
        (moment) => DayBoundaryCalc.isMomentInLogicalDayMinutes(
          day,
          moment,
          dayStartMinutes,
        ),
      );
    },
    clock: () => now,
  );

  /// Tells the scheduler the log changed and waits for it to act.
  Future<void> foodChanged() async {
    scheduler.foodChanged();
    await pumpEventQueue(times: 200);
  }

  Future<void> log(DateTime moment) {
    food.add(moment);
    return foodChanged();
  }

  void expectEveryDay({required int from, String time = '20:00'}) {
    for (var i = from; i <= 56; i++) {
      expect(platform.remindersOn(day(i)), [time], reason: 'day $i');
    }
  }

  setUp(() {
    platform = FakeNotificationPlatform()..install();
    config = _Config();
    food = [];
    foodReads = 0;
    now = at(0, 12);
    scheduler = newScheduler();
  });
  tearDown(() => platform.uninstall());

  for (final target in [TargetPlatform.android, TargetPlatform.iOS]) {
    group('on ${target.name}', () {
      setUp(() => platform.install(platform: target));

      test('food before the reminder skips today and no later day', () async {
        await scheduler.refresh(locale: _en);
        expectEveryDay(from: 0);

        await log(at(0, 12));

        expect(platform.remindersOn(day(0)), isEmpty);
        // The app is not opened again.
        expectEveryDay(from: 1);
        // After the single reminders are used up only the skipped day's
        // weekday goes quiet; the series itself has no end.
        for (var i = 57; i <= 400; i++) {
          expect(
            platform.remindersOn(day(i)),
            i % 7 == 0 ? isEmpty : ['20:00'],
            reason: 'day $i',
          );
        }
        // iOS keeps at most 64 pending notifications per app.
        expect(platform.pending, hasLength(14));
      });
    });
  }

  // The daily reminder replaces its own older one, having one id. These have
  // one each, so on Android ignored ones would pile up in the shade.
  test('a reminder that is ignored is gone when the next one comes', () async {
    Object? timeout(int id) =>
        (platform.pending[id]!['platformSpecifics']! as Map)['timeoutAfter'];

    await scheduler.refresh(locale: _en);
    expect(timeout(0), isNull);

    await log(at(0, 12));
    expect(platform.pending, hasLength(14));
    for (final id in platform.pending.keys) {
      expect(timeout(id), const Duration(days: 1).inMilliseconds);
    }
  });

  test('food after the reminder time changes nothing', () async {
    now = at(0, 20, 1);
    await scheduler.refresh(locale: _en);
    await log(at(0, 20, 1));

    expect(platform.pending.keys, [0]);
  });

  test('deleting the only food of the day brings the reminder back', () async {
    await scheduler.refresh(locale: _en);
    await log(at(0, 9));
    expect(platform.remindersOn(day(0)), isEmpty);

    food.clear();
    await foodChanged();

    expect(platform.pending.keys, [0]);
  });

  test('deleting one of two leaves the day skipped', () async {
    await scheduler.refresh(locale: _en);
    await log(at(0, 9));
    await log(at(0, 10));

    food.removeLast();
    await foodChanged();

    expect(platform.remindersOn(day(0)), isEmpty);
    expectEveryDay(from: 1);
  });

  test('food for another day does not skip today', () async {
    await scheduler.refresh(locale: _en);
    await log(at(-1, 12));
    await log(at(1, 12));
    expect(platform.pending.keys, [0]);
  });

  test('food logged ahead skips its day once that reminder is next', () async {
    now = at(0, 21);
    await scheduler.refresh(locale: _en);
    await log(at(2, 8));
    expect(platform.pending.keys, [0], reason: 'tomorrow comes first');

    await log(at(1, 8));
    expect(platform.remindersOn(day(1)), isEmpty);
    expectEveryDay(from: 2);
  });

  test('each logged day in a row is skipped, the days before return', () async {
    await scheduler.refresh(locale: _en);
    for (var i = 0; i < 10; i++) {
      now = at(i, 12);
      await log(at(i, 12));

      expect(platform.remindersOn(day(i)), isEmpty, reason: 'day $i');
      for (var later = i + 1; later <= i + 56; later++) {
        expect(
          platform.remindersOn(day(later)),
          ['20:00'],
          reason: 'day $later after logging on day $i',
        );
      }
    }
  });

  test('opening the app on a day without food restores every day', () async {
    await scheduler.refresh(locale: _en);
    await log(at(0, 12));

    now = at(1, 9);
    scheduler = newScheduler();
    await scheduler.refresh(locale: _en);

    expect(platform.pending.keys, [0]);
  });

  test('a restart on a logged day keeps it skipped', () async {
    food.add(at(0, 9));
    await scheduler.refresh(locale: _en);

    expect(platform.remindersOn(day(0)), isEmpty);
    expectEveryDay(from: 1);
  });

  test('switching to a profile without food brings today back', () async {
    await scheduler.refresh(locale: _en);
    await log(at(0, 9));

    final firstProfile = food;
    food = [];
    await foodChanged();
    expect(platform.pending.keys, [0]);

    food = firstProfile;
    await foodChanged();
    expect(platform.remindersOn(day(0)), isEmpty);
  });

  group('with the day starting at 04:00', () {
    setUp(() => config.dayStartHours = 4);

    test('food at 02:00 belongs to yesterday and skips nothing', () async {
      now = at(0, 2);
      await scheduler.refresh(locale: _en);
      await log(at(0, 2));

      expect(platform.pending.keys, [0]);
    });

    test('a reminder after midnight is skipped for the day before', () async {
      config.hour = 1;
      now = at(0, 19);
      await scheduler.refresh(locale: _en);
      await log(at(0, 19));

      expect(platform.remindersOn(day(1)), isEmpty);
      for (var i = 2; i <= 57; i++) {
        expect(platform.remindersOn(day(i)), ['01:00'], reason: 'day $i');
      }
    });
  });

  test('a new reminder time and language apply to a skipped day', () async {
    await scheduler.refresh(locale: _en);
    await log(at(0, 9));

    await scheduler.setTime(21, 30, locale: _en);
    expect(platform.remindersOn(day(0)), isEmpty);
    expectEveryDay(from: 1, time: '21:30');

    await scheduler.refresh(locale: const Locale('it'));
    expect(platform.remindersOn(day(0)), isEmpty);
    expect(platform.pending.values.map((n) => n['body']).toSet(), {
      lookupS(const Locale('it')).notificationsDailyReminderBody,
    });

    // The food log knows no language; the last one stays.
    food.clear();
    await foodChanged();
    expect(
      platform.pending[0]?['body'],
      lookupS(const Locale('it')).notificationsDailyReminderBody,
    );
  });

  test('a time already over today leaves the next days alone', () async {
    await scheduler.refresh(locale: _en);
    await log(at(0, 9));

    await scheduler.setTime(11, 0, locale: _en);

    expect(platform.pending.keys, [0]);
    expectEveryDay(from: 1, time: '11:00');
  });

  test('a new time zone is picked up without a restart', () async {
    await scheduler.refresh(locale: _en);
    platform.timeZone = 'America/New_York';
    await log(at(0, 9));

    expect(platform.pending.values.map((n) => n['timeZoneName']).toSet(), {
      'America/New_York',
    });
    expectEveryDay(from: 1);
  });

  group('when the platform fails', () {
    // How many calls a skip makes, so that each of them can fail once.
    const callsOfASkip = 16;

    test('a skip makes $callsOfASkip calls', () async {
      await scheduler.refresh(locale: _en);
      platform.calls.clear();
      await log(at(0, 9));
      expect(platform.calls, hasLength(callsOfASkip));
    });

    for (var failing = 0; failing < callsOfASkip; failing++) {
      test('on call $failing of a skip, no day is lost', () async {
        await scheduler.refresh(locale: _en);
        platform.calls.clear();
        platform.failCall = (call) => call == failing;
        await log(at(0, 9));

        // Back to the plain daily reminder, today included.
        expect(platform.pending.keys, [0]);

        // The next change of the log tries again.
        await log(at(0, 10));
        expect(platform.remindersOn(day(0)), isEmpty);
        expectEveryDay(from: 1);
      });

      test('from call $failing of a skip on, no day is lost', () async {
        // Yesterday was skipped already, so there is no daily reminder to
        // fall back on.
        now = at(-1, 12);
        await scheduler.refresh(locale: _en);
        await log(at(-1, 9));
        now = at(0, 12);
        platform.calls.clear();
        platform.failCall = (call) => call >= failing;
        await log(at(0, 9));

        for (var i = 1; i <= 48; i++) {
          expect(platform.remindersOn(day(i)), isNotEmpty, reason: 'day $i');
        }

        // Start-up puts it right.
        platform.failCall = (_) => false;
        scheduler = newScheduler();
        await scheduler.refresh(locale: _en);
        expect(platform.remindersOn(day(0)), isEmpty);
        expectEveryDay(from: 1);
      });
    }

    test('a permission that is gone is logged, not thrown', () async {
      final records = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(records.add);
      addTearDown(sub.cancel);
      platform.failCall = (_) => true;
      await scheduler.refresh(locale: _en);
      records.clear();

      await log(at(0, 9));

      expect(records.map((r) => r.level), contains(Level.WARNING));
      // Later operations still run.
      platform.failCall = (_) => false;
      await scheduler.refresh(locale: _en);
      expectEveryDay(from: 1);
    });

    test('a food log that cannot be read keeps the reminder', () async {
      scheduler = DailyReminderScheduler(
        config,
        NotificationService(),
        hasFoodOn: (_, _) async => throw StateError('profile switch'),
        clock: () => now,
      );
      await scheduler.refresh(locale: _en);
      expect(platform.pending.keys, [0]);
    });
  });

  group('turning things off', () {
    setUp(() async {
      await scheduler.refresh(locale: _en);
      await log(at(0, 9));
      expect(platform.remindersOn(day(0)), isEmpty);
    });

    test('the reminder: nothing stays pending', () async {
      await scheduler.setEnabled(false, locale: _en);
      expect(platform.pending, isEmpty);

      // And food does not bring it back.
      food.clear();
      await foodChanged();
      expect(platform.pending, isEmpty);
    });

    test('the reminder, when a cancel fails: the switch reads on', () async {
      platform.calls.clear();
      platform.failCall = (call) => call == 3;
      await expectLater(
        scheduler.setEnabled(false, locale: _en),
        throwsA(anything),
      );
      expect(config.enabled, isTrue);
      expect(platform.pending, isNotEmpty);

      // Some days are gone. The next food brings them back, although it
      // does not change which day to leave out.
      platform.failCall = (_) => false;
      await log(at(0, 10));
      expect(platform.remindersOn(day(0)), isEmpty);
      expectEveryDay(from: 1);
    });

    test('everything, for delete-all: nothing stays pending', () async {
      await scheduler.stopAll();
      expect(platform.pending, isEmpty);
    });

    test('the skipping: today is back', () async {
      await scheduler.setSkipsLoggedDays(false, locale: _en);
      expect(config.skips, isFalse);
      expect(platform.pending.keys, [0]);
    });

    test('the skipping, when saving fails: nothing changes', () async {
      final before = {...platform.pending};
      config.failSavingSkips = true;
      await expectLater(
        scheduler.setSkipsLoggedDays(false, locale: _en),
        throwsStateError,
      );
      expect(config.skips, isTrue);
      expect(platform.pending, before);
    });
  });

  test('switching the skipping on applies to food already logged', () async {
    config.skips = false;
    food.add(at(0, 9));
    await scheduler.refresh(locale: _en);
    expect(platform.pending.keys, [0]);

    await scheduler.setSkipsLoggedDays(true, locale: _en);
    expect(platform.remindersOn(day(0)), isEmpty);
    expectEveryDay(from: 1);
  });

  test('with the skipping off, food never reaches the platform', () async {
    config.skips = false;
    await scheduler.refresh(locale: _en);
    platform.calls.clear();

    await log(at(0, 9));

    expect(platform.calls, isEmpty);
    expect(foodReads, 0);
  });

  test(
    'an import checks once, and more food the same day does nothing',
    () async {
      await scheduler.refresh(locale: _en);
      foodReads = 0;
      food.add(at(0, 9));
      for (var i = 0; i < 500; i++) {
        scheduler.foodChanged();
      }
      await pumpEventQueue(times: 200);
      // Once to decide, once more when the reminder is set.
      expect(foodReads, 2);

      platform.calls.clear();
      await log(at(0, 13));
      expect(platform.calls, isEmpty);
    },
  );
}
