import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/logged_time.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Where the clocks go forward at midnight (Egypt, Lebanon, Chile, Cuba) that
/// day has no 00:00: `DateTime(y, m, d)` is 01:00. Read as a moment, the label
/// went back a day beside a later day start, and Home wrote to the row of the
/// day before.
///
/// The zone comes from `TZ`, so the groups that need such a day skip in UTC;
/// `just test_dst` runs them under Africa/Cairo.
final DateTime? _skippedMidnight = [
  for (var i = 0; i < 365; i++) DateTime(2026, 1, 1 + i),
].where((day) => day.hour != 0).firstOrNull;

final _skip = _skippedMidnight == null
    ? 'no day of 2026 starts after midnight in zone '
          '${DateTime.now().timeZoneName}; '
          'run `just test_dst` (TZ=Africa/Cairo)'
    : null;

const _fourAm = 4 * 60;

void main() {
  test('01:00 on a day that has a midnight is a moment', () {
    for (final moment in [
      DateTime(2026, 6, 15, 1),
      DateTime.utc(2026, 6, 15, 1),
    ]) {
      expect(DayBoundaryCalc.isDayLabel(moment), isFalse);
      expect(DayBoundaryCalc.dayKeyOf(moment, _fourAm), '2026-06-14');
    }
  });

  group('a day whose midnight the clocks skip', () {
    late DateTime label;
    late String key;
    late String keyBefore;

    setUp(() {
      label = _skippedMidnight!;
      key = label.toParsedDay();
      keyBefore = DateTime.utc(
        label.year,
        label.month,
        label.day - 1,
      ).toParsedDay();
    });

    test('its label names that day at every day start', () {
      // As an entry stores it, and as the day keys read that entry.
      final clock = LoggedTime.wallClock(label, LoggedTime.offsetOf(label));
      for (final offset in [0, 60, 61, _fourAm, 1439]) {
        for (final value in [label, clock]) {
          final reason = '$value at $offset minutes';
          expect(
            DayBoundaryCalc.dayLabelOf(value, offset).toParsedDay(),
            key,
            reason: reason,
          );
          expect(DayBoundaryCalc.dayKeyOf(value, offset), key, reason: reason);
        }
      }
    });

    test('a time after it still belongs to the day before', () {
      for (final moment in [
        label.add(const Duration(microseconds: 1)),
        label.add(const Duration(minutes: 1)),
        label.add(const Duration(hours: 1)),
      ]) {
        expect(
          DayBoundaryCalc.dayKeyOf(moment, _fourAm),
          keyBefore,
          reason: '$moment',
        );
      }
    });

    group('stored', () {
      late Directory dir;
      late Box<TrackedDayDBO> days;
      late Box<IntakeDBO> intakeBox;
      late FakeHiveDBProvider db;
      late TrackedDayDataSource rows;

      setUp(() async {
        registerHiveAdaptersOnce();
        dir = await Directory.systemTemp.createTemp('skipped_midnight_');
        Hive.init(dir.path);
        days = await Hive.openBox<TrackedDayDBO>('days');
        intakeBox = await Hive.openBox<IntakeDBO>('intakes');
        db = FakeHiveDBProvider(
          trackedDayBox: days,
          intakeBox: intakeBox,
          userActivityBox: await Hive.openBox<UserActivityDBO>('activities'),
          configBox: await Hive.openBox<ConfigDBO>('config'),
        );
        await ConfigDataSource(db).setConfigDayStartOffset(4, 0);
        rows = TrackedDayDataSource(db);
        await rows.saveTrackedDay(
          TrackedDayDBO(
            day: DateTime.utc(label.year, label.month, label.day - 1),
            calorieGoal: 2000,
            caloriesTracked: 0,
          ),
        );
        DayBoundaryCalc.clock = () =>
            DateTime(label.year, label.month, label.day, 12);
      });

      tearDown(() async {
        DayBoundaryCalc.clock = DateTime.now;
        await Hive.close();
        await dir.delete(recursive: true);
      });

      test("Home's today writes to its own row", () async {
        final today = DayBoundaryCalc.currentLogicalDayMinutes(_fourAm);
        expect(await rows.hasTrackedDay(today), isFalse);
        await rows.saveTrackedDayIfAbsent(
          TrackedDayDBO(day: today, calorieGoal: 1800, caloriesTracked: 0),
        );
        await rows.updateDayCalorieGoal(today, 1500);
        await rows.addDayCaloriesTracked(today, 300);

        expect(days.keys, unorderedEquals([keyBefore, key]));
        expect(days.get(key)!.calorieGoal, 1500);
        expect(days.get(key)!.caloriesTracked, 300);
        expect(days.get(keyBefore)!.calorieGoal, 2000);
        expect(days.get(keyBefore)!.caloriesTracked, 0);
      });

      test('an entry imported for it is listed and counted on it', () async {
        // What JsonMealImporter stamps for `"date": "2026-04-24"`.
        final entry = IntakeDBO.fromIntakeEntity(
          IntakeEntity(
            id: 'imported',
            unit: 'g',
            amount: 100,
            type: IntakeTypeEntity.lunch,
            meal: _toast,
            dateTime: DateTime.parse(key),
          ),
        );
        await intakeBox.put(entry.id, entry);
        await rows.saveTrackedDayIfAbsent(
          TrackedDayDBO(
            day: entry.dateTime,
            calorieGoal: 1800,
            caloriesTracked: 200,
            carbsTracked: 40,
            fatTracked: 2,
            proteinTracked: 6,
          ),
        );

        final listed = await IntakeDataSource(db).getAllIntakesByDate(
          IntakeTypeDBO.lunch,
          DateTime.utc(label.year, label.month, label.day),
          dayStartOffsetHours: 4,
        );
        expect(listed.map((intake) => intake.id), ['imported']);
        expect(days.keys, unorderedEquals([keyBefore, key]));
        // The check on app start agrees with the listing: nothing to move.
        expect(await reconcileTrackedDays(db, offsetMinutes: _fourAm), 0);
      });
    });
  }, skip: _skip);
}

final _toast = MealEntity(
  code: null,
  name: 'Toast',
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: 100,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: 200,
    carbohydrates100: 40,
    fat100: 2,
    proteins100: 6,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);
