import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/step_intake_serving_usecase.dart';
import 'package:opennutritracker/core/utils/calc/serving_step_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// 250 kcal, 50 g carbs, 2 g fat and 10 g protein per 100 of [mealUnit].
MealEntity _bread({
  double? servingQuantity,
  String? servingSize,
  String mealUnit = 'g',
}) => MealEntity(
  code: 'bread',
  name: 'Bread',
  url: null,
  mealQuantity: null,
  mealUnit: mealUnit,
  servingQuantity: servingQuantity,
  servingUnit: null,
  servingSize: servingSize,
  nutriments: MealNutrimentsEntity(
    energyKcal100: 250,
    carbohydrates100: 50,
    fat100: 2,
    proteins100: 10,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.off,
);

IntakeEntity _intake(
  double amount, {
  MealEntity? meal,
  String unit = 'g',
  DateTime? dateTime,
}) => IntakeEntity(
  id: 'bread',
  unit: unit,
  amount: amount,
  type: IntakeTypeEntity.breakfast,
  meal: meal ?? _bread(servingQuantity: 8),
  dateTime: dateTime ?? DateTime(2026, 5, 4, 9, 30),
);

/// Fails the macro write of a step, after the amount and the calories.
class _FailingTrackedDays extends TrackedDayRepository {
  bool fails = true;

  _FailingTrackedDays(super.dataSource);

  @override
  Future<void> addDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {
    if (fails) throw StateError('disk full');
    await super.addDayMacrosTracked(
      day,
      carbsTracked: carbsTracked,
      fatTracked: fatTracked,
      proteinTracked: proteinTracked,
    );
  }
}

/// Cannot put an amount back once a step has been saved.
class _FailingIntakes extends IntakeRepository {
  var _writes = 0;

  _FailingIntakes(super.dataSource);

  @override
  Future<IntakeEntity?> updateIntake(
    String intakeId,
    Map<String, dynamic> fields,
  ) {
    if (++_writes > 1) throw StateError('disk full');
    return super.updateIntake(intakeId, fields);
  }
}

void main() {
  group('ServingStepCalc', () {
    test('a step is the serving size, whatever unit was logged', () {
      for (final unit in ['serving', 'g', 'oz']) {
        expect(ServingStepCalc.stepOf(_intake(16, unit: unit)), 8);
      }
      final milk = _bread(servingQuantity: 200, mealUnit: 'ml');
      expect(ServingStepCalc.stepOf(_intake(200, meal: milk, unit: 'ml')), 200);
    });

    test('a serving size given only as text counts', () {
      final meal = _bread(servingSize: '1 slice (25 g)');
      expect(ServingStepCalc.stepOf(_intake(25, meal: meal)), 25);
    });

    test('a food without a usable serving size has no step', () {
      for (final meal in [
        _bread(),
        _bread(servingSize: ''),
        _bread(servingSize: '1 egg'),
        _bread(servingQuantity: 0),
        _bread(servingQuantity: -5),
        _bread(servingQuantity: double.nan),
        _bread(servingQuantity: double.infinity),
      ]) {
        final intake = _intake(100, meal: meal, unit: 'serving');
        expect(ServingStepCalc.stepOf(intake), isNull);
        expect(ServingStepCalc.amountAfter(intake, add: true), isNull);
        expect(ServingStepCalc.amountAfter(intake, add: false), isNull);
      }
    });

    test('taking one off never leaves nothing', () {
      double? less(double amount) =>
          ServingStepCalc.amountAfter(_intake(amount), add: false);
      expect(less(16), 8);
      expect(less(12), 4, reason: 'one and a half servings leave a half');
      expect(less(8), isNull);
      expect(less(8.1), isNull, reason: 'the last serving, logged as an ounce');
      expect(less(8.7), isNull);
      expect(less(9), 1);
      expect(less(5), isNull);
      expect(less(0), isNull);
    });

    test('adding one works from any amount', () {
      double? more(double amount) =>
          ServingStepCalc.amountAfter(_intake(amount), add: true);
      expect(more(0), 8);
      expect(more(5), 13);
      expect(more(double.nan), isNull);
    });
  });

  group('StepIntakeServingUsecase', () {
    var tag = 0;
    late FakeHiveDBProvider db;
    late Box<IntakeDBO> intakeBox;
    late Box<TrackedDayDBO> dayBox;
    late StepIntakeServingUsecase usecase;

    setUpAll(registerHiveAdaptersOnce);

    setUp(() async {
      Future<Box<T>> open<T>(String name) =>
          Hive.openBox<T>('step_${name}_$tag', bytes: Uint8List(0));
      tag++;
      intakeBox = await open<IntakeDBO>('intake');
      dayBox = await open<TrackedDayDBO>('day');
      db = FakeHiveDBProvider(
        configBox: await open<ConfigDBO>('config'),
        intakeBox: intakeBox,
        trackedDayBox: dayBox,
      );
      await ConfigDataSource(db).initializeConfig();
      usecase = StepIntakeServingUsecase(
        IntakeRepository(IntakeDataSource(db)),
        TrackedDayRepository(TrackedDayDataSource(db)),
      );
    });

    Future<void> log(IntakeEntity intake, {DateTime? rowDay}) async {
      await IntakeRepository(IntakeDataSource(db)).addIntake(intake);
      final day = rowDay ?? DateTime(2026, 5, 4);
      await dayBox.put(
        day.toParsedDay(),
        TrackedDayDBO(
          day: day,
          calorieGoal: 2000,
          caloriesTracked: 1000,
          carbsGoal: 250,
          carbsTracked: 100,
          fatGoal: 70,
          fatTracked: 40,
          proteinGoal: 100,
          proteinTracked: 60,
        ),
      );
    }

    double amount() => intakeBox.values.single.amount;
    TrackedDayDBO row([DateTime? day]) =>
        dayBox.get((day ?? DateTime(2026, 5, 4)).toParsedDay())!;

    void expectTotals(double kcal, double carbs, double fat, double protein) {
      expect(row().caloriesTracked, closeTo(kcal, 1e-9));
      expect(row().carbsTracked, closeTo(carbs, 1e-9));
      expect(row().fatTracked, closeTo(fat, 1e-9));
      expect(row().proteinTracked, closeTo(protein, 1e-9));
    }

    test('the day\'s totals follow a step up and back down', () async {
      await log(_intake(8));
      await usecase.step('bread', add: true);
      expect(amount(), 16);
      expectTotals(1020, 104, 40.16, 60.8);

      await usecase.step('bread', add: false);
      expect(amount(), 8);
      expectTotals(1000, 100, 40, 60);
    });

    test('taps that overlap each count once', () async {
      await log(_intake(8));
      await Future.wait([
        for (var i = 0; i < 5; i++) usecase.step('bread', add: true),
      ]);
      expect(amount(), 48);
      expectTotals(1100, 120, 40.8, 64);
    });

    test('overlapping − taps stop at the last serving', () async {
      await log(_intake(24));
      await Future.wait([
        for (var i = 0; i < 5; i++) usecase.step('bread', add: false),
      ]);
      expect(amount(), 8);
      expect(intakeBox, hasLength(1));
      expectTotals(960, 92, 39.68, 58.4);
    });

    test('a food without a serving size is left alone', () async {
      await log(_intake(100, meal: _bread()));
      await usecase.step('bread', add: true);
      expect(amount(), 100);
      expectTotals(1000, 100, 40, 60);
    });

    test('an entry deleted before the tap is left alone', () async {
      await log(_intake(8));
      await intakeBox.clear();
      await usecase.step('bread', add: true);
      expect(intakeBox.isEmpty, isTrue);
      expectTotals(1000, 100, 40, 60);
    });

    test('a day without a row still changes the amount', () async {
      await log(_intake(8));
      await dayBox.clear();
      await usecase.step('bread', add: true);
      expect(amount(), 16);
      expect(dayBox.isEmpty, isTrue);
    });

    test('the totals change on the day the entry is listed on', () async {
      // 02:00 with a day that starts at 04:00 belongs to the day before.
      await ConfigDataSource(db).setConfigDayStartOffsetHours(4);
      await log(
        _intake(8, dateTime: DateTime(2026, 5, 5, 2)),
        rowDay: DateTime(2026, 5, 4),
      );
      await dayBox.put(
        DateTime(2026, 5, 5).toParsedDay(),
        TrackedDayDBO(
          day: DateTime(2026, 5, 5),
          calorieGoal: 2000,
          caloriesTracked: 300,
        ),
      );
      await usecase.step('bread', add: true);
      expect(row(DateTime(2026, 5, 4)).caloriesTracked, 1020);
      expect(row(DateTime(2026, 5, 5)).caloriesTracked, 300);
    });

    test('a failed step is undone, and the next one counts once', () async {
      final days = _FailingTrackedDays(TrackedDayDataSource(db));
      usecase = StepIntakeServingUsecase(
        IntakeRepository(IntakeDataSource(db)),
        days,
      );
      await log(_intake(8));
      await expectLater(usecase.step('bread', add: true), throwsStateError);
      expect(amount(), 8);
      expectTotals(1000, 100, 40, 60);

      days.fails = false;
      await usecase.step('bread', add: true);
      expect(amount(), 16);
      expectTotals(1020, 104, 40.16, 60.8);
    });

    test('the totals go back even when the amount cannot', () async {
      usecase = StepIntakeServingUsecase(
        _FailingIntakes(IntakeDataSource(db)),
        _FailingTrackedDays(TrackedDayDataSource(db)),
      );
      await log(_intake(8));
      await expectLater(usecase.step('bread', add: true), throwsStateError);
      expectTotals(1000, 100, 40, 60);
    });

    test('a tap overtaken by a profile switch changes nothing', () async {
      await log(_intake(8));
      final release = Completer<void>();
      final writer = withTrackedDayLock(() => release.future);
      final switching = withProfileSwitchLock(() async {});
      final step = usecase.step('bread', add: true);
      release.complete();
      await Future.wait([writer, switching, step]);
      expect(amount(), 8);
      expectTotals(1000, 100, 40, 60);
    });
  });
}
