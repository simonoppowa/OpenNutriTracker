import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/utils/day_range.dart';
import 'package:opennutritracker/features/diary/domain/entity/period_summary_entity.dart';
import 'package:opennutritracker/features/diary/domain/usecase/get_period_summary_usecase.dart';

import '../../helpers/hive_test_setup.dart';

class _Intakes extends Fake implements IntakeRepository {
  _Intakes(this.dbos);

  final List<IntakeDBO> dbos;

  @override
  Future<List<IntakeDBO>> getAllIntakesDBO() async => dbos;
}

class _TrackedDays extends Fake implements TrackedDayRepository {
  _TrackedDays(this.dbos);

  final List<TrackedDayDBO> dbos;

  @override
  Future<List<TrackedDayDBO>> getAllTrackedDaysDBO() async => dbos;
}

class _Config extends Fake implements ConfigRepository {
  _Config(this.dayStartOffsetHours);

  final int dayStartOffsetHours;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    dayStartOffsetHours: dayStartOffsetHours,
  );
}

/// 100 g of a food with [kcal], 10 g carbs, 5 g fat and 2 g protein.
IntakeDBO _food(
  DateTime at,
  double? kcal, {
  IntakeTypeDBO type = IntakeTypeDBO.lunch,
  double amount = 100,
  int? loggedUtcOffsetMinutes,
}) => IntakeDBO(
  id: '$at-$kcal',
  unit: 'g',
  amount: amount,
  type: type,
  meal: MealDBO(
    code: null,
    name: 'Food',
    brands: null,
    thumbnailImageUrl: null,
    mainImageUrl: null,
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: null,
    servingSize: null,
    source: MealSourceDBO.custom,
    nutriments: MealNutrimentsDBO(
      energyKcal100: kcal,
      carbohydrates100: 10,
      fat100: 5,
      proteins100: 2,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
  ),
  dateTime: at,
  loggedUtcOffsetMinutes: loggedUtcOffsetMinutes,
);

/// A row whose running total disagrees with the entries on purpose.
TrackedDayDBO _row(DateTime day, double goal) =>
    TrackedDayDBO(day: day, calorieGoal: goal, caloriesTracked: 9999);

void main() {
  Future<PeriodSummaryEntity> summary(
    DayRange range, {
    List<IntakeDBO> intakes = const [],
    List<TrackedDayDBO> rows = const [],
    int dayStartOffsetHours = 0,
  }) => GetPeriodSummaryUsecase(
    _Intakes(intakes),
    _TrackedDays(rows),
    _Config(dayStartOffsetHours),
  ).getSummary(range);

  final week = DayRange(DateTime(2026, 10, 5), DateTime(2026, 10, 7));

  test('sums the entries of each day, whatever meal they are in', () async {
    final result = await summary(
      week,
      intakes: [
        _food(DateTime(2026, 10, 5, 8), 300, type: IntakeTypeDBO.breakfast),
        _food(DateTime(2026, 10, 5, 23, 59), 200, type: IntakeTypeDBO.snack),
        _food(DateTime(2026, 10, 7), 100),
        // Just outside.
        _food(DateTime(2026, 10, 4, 23, 59), 1000),
        _food(DateTime(2026, 10, 8), 1000),
      ],
    );

    expect(result.days.map((day) => day.eaten), [
      const PeriodFiguresEntity(kcal: 500, carbs: 20, fat: 10, protein: 4),
      null,
      const PeriodFiguresEntity(kcal: 100, carbs: 10, fat: 5, protein: 2),
    ]);
    expect(result.loggedDays, 2);
    // Over the two logged days, not over three.
    expect(
      result.dailyAverage,
      const PeriodFiguresEntity(kcal: 300, carbs: 15, fat: 7.5, protein: 3),
    );
  });

  test('compares a day only with the goal stored for it', () async {
    final result = await summary(
      week,
      intakes: [_food(DateTime(2026, 10, 5, 8), 300)],
      rows: [
        _row(DateTime(2026, 10, 4), 1000),
        _row(DateTime(2026, 10, 6), 2100),
        _row(DateTime(2026, 10, 7), 0),
      ],
    );

    expect(result.days.map((day) => day.kcalGoal), [null, 2100, null]);
    // A row alone does not make a day logged.
    expect(result.days.map((day) => day.eaten != null), [true, false, false]);
  });

  test('a zero-calorie food is logged, nothing at all is not', () async {
    final result = await summary(
      week,
      intakes: [
        _food(DateTime(2026, 10, 5, 8), 0),
        _food(DateTime(2026, 10, 6, 8), null),
      ],
    );

    expect(result.days.map((day) => day.eaten?.kcal), [0, 0, null]);
    expect(result.loggedDays, 2);
  });

  test('a stored value that is not a number does not blank the day', () async {
    final result = await summary(
      week,
      intakes: [
        _food(DateTime(2026, 10, 5, 7), double.nan),
        _food(DateTime(2026, 10, 5, 8), 100, amount: double.nan),
        _food(DateTime(2026, 10, 5, 9), 250),
      ],
      rows: [_row(DateTime(2026, 10, 5), double.nan)],
    );

    expect(result.days.first.eaten!.kcal, 250);
    expect(result.days.first.eaten!.carbs, 20);
    expect(result.days.first.kcalGoal, isNull);
    expect(result.dailyAverage!.kcal, 250);
  });

  test('puts a food on the day the Diary lists it on', () async {
    final result = await summary(
      week,
      dayStartOffsetHours: 4,
      intakes: [
        _food(DateTime(2026, 10, 5, 3, 59), 1000), // still the 4th
        _food(DateTime(2026, 10, 6, 2), 200), // still the 5th
        _food(DateTime(2026, 10, 8, 3), 300), // still the 7th
        _food(DateTime.utc(2026, 10, 6), 400), // added from the calendar
      ],
    );

    expect(result.days.map((day) => day.eaten?.kcal), [200, 400, 300]);
  });

  test('keeps a food on the day it was logged after a zone change', () async {
    final result = await summary(
      week,
      intakes: [
        // 22:30 on the 5th in UTC-3, read further east.
        _food(
          DateTime.utc(2026, 10, 6, 1, 30).toLocal(),
          200,
          loggedUtcOffsetMinutes: -180,
        ),
        // 00:30 on the 7th in UTC+13, read further west.
        _food(
          DateTime.utc(2026, 10, 6, 11, 30).toLocal(),
          300,
          loggedUtcOffsetMinutes: 780,
        ),
      ],
    );

    expect(result.days.map((day) => day.eaten?.kcal), [200, null, 300]);
  });

  test(
    'keeps a goal on the day it was stored for after a zone change',
    () async {
      Hive.init('.');
      registerHiveAdaptersOnce();
      final box = await Hive.openBox<TrackedDayDBO>(
        'period_summary_${DateTime.now().microsecondsSinceEpoch}',
      );
      addTearDown(box.deleteFromDisk);
      // Midnights written further east read as the evening before here, so
      // only a row's key still names its day (#1309).
      await box.put('2026-10-05', _row(DateTime(2026, 10, 4, 19), 1900));
      await box.put('2026-10-06', _row(DateTime(2026, 10, 5, 19), 2100));
      await box.put('2026-10-08', _row(DateTime(2026, 10, 7, 19), 2500));

      final result = await summary(week, rows: box.values.toList());

      expect(result.days.map((day) => day.kcalGoal), [1900, 2100, null]);
    },
  );

  test('has no average without a logged day', () async {
    final result = await summary(
      DayRange(DateTime(2026, 10, 5), DateTime(2026, 10, 5)),
    );

    expect(result.days, hasLength(1));
    expect(result.loggedDays, 0);
    expect(result.dailyAverage, isNull);
  });
}
