import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/set_day_boundary_usecase.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';

import '../helpers/active_energy_harness.dart';

class _FailingAddActivity extends Fake implements AddUserActivityUsecase {
  @override
  Future<void> addUserActivity(UserActivityEntity userActivityEntity) =>
      throw StateError('full disk');
}

/// The marker on a day whose calorie goal came from active energy (#1756).
/// A workout is part of the active energy already, so nothing done to an
/// activity may move such a goal, also once the day is over.
void main() {
  late ActiveEnergyHarness app;
  final today = DateTime.utc(2026, 10, 14);
  final yesterday = DateTime.utc(2026, 10, 13);

  setUp(() async => app = await ActiveEnergyHarness.open());
  tearDown(() => app.close());

  List<double?> goalsOf(TrackedDayDBO row) => [
    row.calorieGoal,
    row.carbsGoal,
    row.fatGoal,
    row.proteinGoal,
  ];

  /// A row for yesterday that got its goal from active energy.
  Future<TrackedDayDBO> markedYesterday() async {
    await app.switchOn();
    final row = await app.addRow(today);
    await app.days.delete('2026-10-14');
    final marked = TrackedDayDBO.fromJson(
      (jsonDecode(jsonEncode(row)) as Map<String, dynamic>)
        ..['day'] = '2026-10-13T00:00:00.000',
    );
    await app.days.put('2026-10-13', marked);
    return marked;
  }

  group('is set', () {
    test('on a new row of today, and not on one of another day', () async {
      await app.switchOn();

      expect((await app.addRow(today)).goalFromActiveEnergy, isTrue);
      expect((await app.addRow(yesterday)).goalFromActiveEnergy, isNull);
      expect(
        (await app.addRow(DateTime.utc(2026, 10, 15))).goalFromActiveEnergy,
        isNull,
      );
    });

    test('not when the goal goes by the activity level after all', () async {
      await app.switchOn(
        const ActiveEnergyReading.missing(ActiveEnergyFallback.noData),
      );
      expect((await app.addRow(today)).goalFromActiveEnergy, isNull);
      await app.days.clear();

      await app.storeReading(const ActiveEnergyReading.measured(20000));
      expect((await app.addRow(today)).goalFromActiveEnergy, isNull);
    });

    test('and taken away as today\'s goals are written again', () async {
      final row = await app.addRow(today);
      expect(row.goalFromActiveEnergy, isNull);

      await app.switchOn();
      await app.refreshTodayGoals.refreshTodayGoals();
      expect(row.goalFromActiveEnergy, isTrue);
      expect(row.calorieGoal, kcal(1930));

      await app.config.setConfigFixedKcalGoal(2000);
      await app.refreshTodayGoals.refreshTodayGoals();
      expect(row.goalFromActiveEnergy, isNull);
      expect(row.calorieGoal, 2000);
    });

    test('with all goals written in one step too', () async {
      final row = await app.addRow(today);
      await app.switchOn();

      await app.addTrackedDay.updateDayGoals(
        today,
        calorieGoal: 1930,
        carbsGoal: 290,
        fatGoal: 54,
        proteinGoal: 72,
      );
      expect(row.goalFromActiveEnergy, isTrue);
    });

    test('not by macro goals on their own', () async {
      final row = await app.addRow(today);
      await app.switchOn();

      await app.addTrackedDay.updateDayMacroGoals(today, carbsGoal: 290);
      expect(row.goalFromActiveEnergy, isNull);
    });
  });

  test('logging, changing and deleting an activity leaves a marked day\'s '
      'goals alone', () async {
    for (final day in [today, yesterday]) {
      final row = day == today
          ? await app.switchOn().then((_) => app.addRow(today))
          : await markedYesterday();
      final before = goalsOf(row);

      await app.logActivity.logActivity(
        app.ride(DateTime(day.year, day.month, day.day, 12)),
        day: day,
      );
      expect(goalsOf(row), before);

      await app.addTrackedDay.increaseDayCalorieGoal(day, 100);
      await app.addTrackedDay.addDayActivityMacroGoals(day, 100);
      await app.addTrackedDay.reduceDayCalorieGoal(day, 400);
      await app.addTrackedDay.addDayActivityMacroGoals(day, -400);
      expect(goalsOf(row), before);
      expect(row.goalFromActiveEnergy, isTrue);
    }
  });

  test('an activity that could not be stored leaves a past marked day as it '
      'was, marker included', () async {
    final row = await markedYesterday();
    final before = goalsOf(row);
    final failing = LogUserActivityUsecase(
      _FailingAddActivity(),
      app.addTrackedDay,
      app.kcalGoal,
      app.macroGoal,
      getTrackedDay: app.getTrackedDay,
    );

    await expectLater(
      failing.logActivity(app.ride(DateTime(2026, 10, 13, 12)), day: yesterday),
      throwsStateError,
    );

    expect(goalsOf(row), before);
    expect(row.goalFromActiveEnergy, isTrue);
  });

  test('an activity that creates today\'s row is not added to its '
      'goal', () async {
    await app.switchOn();

    await app.logActivity.logActivity(app.ride(app.now), day: today);

    expect(app.row(today)!.calorieGoal, kcal(1930));
    expect(app.row(today)!.goalFromActiveEnergy, isTrue);
  });

  test('an activity still raises a day that is not marked', () async {
    await app.switchOn();
    final row = await app.addRow(yesterday);

    await app.logActivity.logActivity(
      app.ride(DateTime(2026, 10, 13, 12)),
      day: yesterday,
    );

    expect(row.calorieGoal, kcal(2659));
    expect(row.goalFromActiveEnergy, isNull);
  });

  test('a change that fails half-way leaves goal and marker as they '
      'were', () async {
    final row = await app.addRow(today);
    final before = goalsOf(row);
    await app.switchOn();

    await expectLater(
      app.trackedDays.changeEntryOnDay(today, () async {
        await app.refreshTodayGoals.refreshTodayGoals();
        expect(row.goalFromActiveEnergy, isTrue);
        throw StateError('full disk');
      }),
      throwsStateError,
    );
    expect(goalsOf(row), before);
    expect(row.goalFromActiveEnergy, isNull);
  });

  group('a changed "Day starts at"', () {
    test('moves no activity energy onto or off a marked day', () async {
      final row = await markedYesterday();
      final before = goalsOf(row);
      // At 02:00 on the 14th, which a 04:00 start lists on the 13th.
      await app.logActivity.logActivity(
        app.ride(DateTime(2026, 10, 14, 2)),
        day: today,
      );

      await SetDayBoundaryUsecase(app.db, app.config).setDayBoundary(4, 0);
      expect(goalsOf(row), before);
      await SetDayBoundaryUsecase(app.db, app.config).setDayBoundary(0, 0);
      expect(goalsOf(row), before);
      expect(row.goalFromActiveEnergy, isTrue);
    });

    test('does not start another day with a goal from active energy', () async {
      // An ordinary day further away than the marked one.
      await app.addRow(DateTime.utc(2026, 10, 9));
      await markedYesterday();
      await app.activities.clear();
      // At 02:00 on the 13th: listed on the 12th, which has no row.
      await app.logActivity.logActivity(
        app.ride(DateTime(2026, 10, 13, 2)),
        day: yesterday,
      );

      await SetDayBoundaryUsecase(app.db, app.config).setDayBoundary(4, 0);

      final created = app.row(DateTime.utc(2026, 10, 12))!;
      expect(created.calorieGoal, kcal(2659));
      expect(created.goalFromActiveEnergy, isNull);
    });

    test(
      'gives a new day no goal when only marked days could tell it',
      () async {
        await markedYesterday();
        await app.logActivity.logActivity(
          app.ride(DateTime(2026, 10, 13, 2)),
          day: yesterday,
        );

        await SetDayBoundaryUsecase(app.db, app.config).setDayBoundary(4, 0);

        final created = app.row(DateTime.utc(2026, 10, 12))!;
        expect(created.hasNoGoal, isTrue);
        expect(created.carbsGoal, isNull);
        expect(created.goalFromActiveEnergy, isNull);
      },
    );
  });

  group('in a backup', () {
    test('survives JSON and CSV', () async {
      final row = await markedYesterday();
      final other = await app.addRow(DateTime.utc(2026, 10, 9));

      final json = TrackedDayDBO.fromJson(
        jsonDecode(jsonEncode(row)) as Map<String, dynamic>,
      );
      expect(json.goalFromActiveEnergy, isTrue);

      final csv = CsvDataExporter.parseTrackedDaysFromCsv(
        CsvDataExporter.trackedDaysToCsv([row, other]),
      );
      expect([for (final day in csv) day.goalFromActiveEnergy], [true, null]);
    });

    test('from an older build is missing, and the day keeps moving with its '
        'activities', () async {
      final json =
          jsonDecode(jsonEncode(await markedYesterday()))
              as Map<String, dynamic>;
      expect(json.remove('goalFromActiveEnergy'), isTrue);
      final old = TrackedDayDBO.fromJson(json);
      expect(old.goalFromActiveEnergy, isNull);

      await app.trackedDays.saveAllTrackedDays([old]);
      await app.addTrackedDay.increaseDayCalorieGoal(yesterday, 300);
      expect(app.row(yesterday)!.calorieGoal, kcal(2230));
    });

    test('keeps the goal from moving when other activities are '
        'restored onto the day', () async {
      final marked = await markedYesterday();
      final goals = goalsOf(marked);
      final copy = TrackedDayDBO.fromJson(
        jsonDecode(jsonEncode(marked)) as Map<String, dynamic>,
      );
      // The device has an activity of its own on the day.
      await app.activityRepository.addUserActivity(
        app.ride(DateTime(2026, 10, 13, 9)),
      );

      await restoreTrackedDays(
        app.db,
        app.config,
        write: () => app.trackedDays.saveAllTrackedDays([copy]),
        importedDayKeys: {'2026-10-13'},
        importedActivities: const [],
        keyedByOffsetMinutes: 0,
      );

      expect(goalsOf(app.row(yesterday)!), goals);
      expect(app.row(yesterday)!.goalFromActiveEnergy, isTrue);
    });
  });

  test('is part of the entity', () async {
    final entity = TrackedDayEntity.fromTrackedDayDBO(await markedYesterday());

    expect(entity.goalFromActiveEnergy, isTrue);
    expect(
      TrackedDayDBO.fromTrackedDayEntity(entity).goalFromActiveEnergy,
      isTrue,
    );
  });
}
