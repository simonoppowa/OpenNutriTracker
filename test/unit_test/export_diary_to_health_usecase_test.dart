import 'dart:async';
import 'dart:io' show sleep;
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/health/health_export_records.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/water_intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/health_export_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

class _Replaced {
  final DateTime from;
  final DateTime to;
  final List<ExportedMeal> meals;
  final List<ExportedWater> water;

  _Replaced(this.from, this.to, this.meals, this.water);
}

class _FakeHealthService extends Fake implements HealthService {
  final replaced = <_Replaced>[];
  bool refuse = false;

  /// Refuses a meal or a drink Health Connect's record classes do, after the
  /// day was cleared, as the real one does.
  bool enforcesLimits = false;

  Future<void> Function()? permissionsAsked;

  /// While set, no call is answered. Each still takes effect, all of it,
  /// once this ends.
  Future<void>? silentUntil;

  /// Whether that is the clear before the writes, which then never follow.
  bool silentInDelete = false;

  /// Refuses after the clear, before anything is written, as a store does
  /// that lost a grant, or an app that is killed there.
  bool failAfterClear = false;

  /// Whether both write grants are held, and how often that was asked.
  bool permitted = true;
  int permissionChecks = 0;

  /// What HealthKit's own switches leave on.
  Set<ExportedNutrient> writable = ExportedNutrient.values.toSet();

  @override
  Future<Set<ExportedNutrient>> writableNutrients() async => writable;

  @override
  Future<bool> hasExportPermissions() async {
    permissionChecks++;
    await permissionsAsked?.call();
    return permitted;
  }

  /// Refuses only the day whose window starts here.
  DateTime? refuseFrom;

  /// How many more calls the store takes before it refuses, as one does once
  /// its request quota is spent.
  int? budget;

  /// The meals the store holds, kept as the real service does: the window
  /// is cleared first and the meals are written after it.
  final held = <ExportedMeal>[];

  /// Runs between the clear and the writes, so a test can act mid-run.
  Future<void> Function()? onReplace;

  @override
  Future<void> replaceExportedDay({
    required DateTime from,
    required DateTime to,
    required List<ExportedMeal> meals,
    required List<ExportedWater> water,
    required List<ExportedWeight> weights,
  }) async {
    if (silentUntil case final answered?) {
      throw HealthStoreSilentException(
        mayWrite: meals.isNotEmpty && !silentInDelete,
        answered.then((_) {
          held.removeWhere(
            (meal) => !meal.time.isBefore(from) && meal.time.isBefore(to),
          );
          if (!silentInDelete) held.addAll(meals);
        }),
      );
    }
    if (refuse || from == refuseFrom) throw StateError('refused');
    if (budget case final left?) {
      if (left == 0) throw StateError('quota spent');
      budget = left - 1;
    }
    replaced.add(_Replaced(from, to, meals, water));
    held.removeWhere(
      (meal) => !meal.time.isBefore(from) && meal.time.isBefore(to),
    );
    await onReplace?.call();
    if (failAfterClear) throw StateError('refused after the clear');
    if (enforcesLimits) {
      for (final meal in meals) {
        for (final (value, max) in [
          (meal.energyKcal, 100000),
          (meal.carbsGram, 100000),
          (meal.proteinGram, 100000),
          (meal.fatGram, 100000),
          (meal.fiberGram, 100000),
          (meal.sugarGram, 100000),
          (meal.saturatedFatGram, 100000),
          (meal.sodiumGram, 100),
          for (final MapEntry(key: nutrient, value: grams)
              in meal.nutrients.entries)
            (grams, _fats.contains(nutrient) ? 100000 : 100),
        ]) {
          if (value != null && !(value >= 0 && value <= max)) {
            throw StateError('$value is out of range');
          }
        }
        held.add(meal);
      }
      for (final drink in water) {
        if (drink.millilitres < 0 || drink.millilitres > 100000) {
          throw StateError('${drink.millilitres} ml is out of range');
        }
      }
      return;
    }
    held.addAll(meals);
  }

  @override
  Future<void> clearExported({required DateTime from, required DateTime to}) =>
      replaceExportedDay(
        from: from,
        to: to,
        meals: const [],
        water: const [],
        weights: const [],
      );

  List<DateTime> get heldTimes => [for (final meal in held) meal.time]..sort();
}

const _fats = {
  ExportedNutrient.monounsaturatedFat,
  ExportedNutrient.polyunsaturatedFat,
  ExportedNutrient.transFat,
};

/// A food that gives every nutrient, each in the unit the app keeps it in.
MealEntity _salmon({double? iron = 0.8}) => MealEntity(
  code: 'salmon',
  name: 'Salmon',
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: 200,
    carbohydrates100: 0,
    fat100: 13,
    proteins100: 20,
    sugars100: 0,
    saturatedFat100: 3,
    fiber100: 0,
    monounsaturatedFat100: 4,
    polyunsaturatedFat100: 3.5,
    transFat100: 0.1,
    cholesterol100: 55,
    sodium100: 60,
    potassium100: 360,
    magnesium100: 27,
    calcium100: 9,
    iron100: iron,
    zinc100: 0.4,
    phosphorus100: 240,
    vitaminA100: 58,
    vitaminC100: 3.9,
    vitaminD100: 11,
    vitaminB6100: 0.6,
    vitaminB12100: 3.2,
    niacin100: 8.7,
  ),
  source: MealSourceEntity.custom,
);

final _oats = MealEntity(
  code: 'oats',
  name: 'Oats',
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 380,
    carbohydrates100: 60,
    fat100: 7,
    proteins100: 13,
    sugars100: 1,
    saturatedFat100: 1.2,
    fiber100: 10,
    sodium100: 6,
  ),
  source: MealSourceEntity.custom,
);

/// A food that gives its energy and one macro, the macro being a real 0.
final _quickAdd = MealEntity(
  code: 'quick',
  name: 'Quick add',
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 200,
    carbohydrates100: null,
    fat100: 0,
    proteins100: null,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

IntakeEntity _intake({
  required String id,
  required DateTime at,
  IntakeTypeEntity type = IntakeTypeEntity.breakfast,
  double amount = 50,
  MealEntity? meal,
}) => IntakeEntity(
  id: id,
  unit: 'g',
  amount: amount,
  type: type,
  meal: meal ?? _oats,
  dateTime: at,
);

void main() {
  final now = DateTime(2026, 5, 23, 12, 0);
  final today = DateTime(2026, 5, 23);
  final yesterday = DateTime(2026, 5, 22);
  final yesterdayMorning = yesterday.add(const Duration(hours: 9));

  late Box<ConfigDBO> configBox;
  late Box<IntakeDBO> intakeBox;
  late Box<WaterIntakeDBO> waterBox;
  late Box<WeightLogDBO> weightBox;
  late ConfigDataSource configDataSource;
  late IntakeRepository intakeRepository;
  late WaterIntakeRepository waterRepository;
  late _FakeHealthService healthService;
  late FakeHiveDBProvider provider;
  late ExportDiaryToHealthUsecase usecase;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    Hive.init('.');
    // In memory: a pass records each step it takes, and flushing every one
    // of them to disk takes the interruption tests past their time limit.
    configBox = await Hive.openBox<ConfigDBO>(
      'health_export_config_test',
      bytes: Uint8List(0),
    );
    intakeBox = await Hive.openBox<IntakeDBO>(
      'health_export_intake_test',
      bytes: Uint8List(0),
    );
    waterBox = await Hive.openBox<WaterIntakeDBO>(
      'health_export_water_test',
      bytes: Uint8List(0),
    );
    weightBox = await Hive.openBox<WeightLogDBO>(
      'health_export_weight_test',
      bytes: Uint8List(0),
    );
    await configBox.clear();
    await intakeBox.clear();
    await waterBox.clear();

    provider = FakeHiveDBProvider(
      configBox: configBox,
      intakeBox: intakeBox,
      waterIntakeBox: waterBox,
      weightLogBox: weightBox,
    );
    configDataSource = ConfigDataSource(provider);
    await configDataSource.initializeConfig();
    intakeRepository = IntakeRepository(IntakeDataSource(provider));
    waterRepository = WaterIntakeRepository(WaterIntakeDataSource(provider));
    healthService = _FakeHealthService();
    usecase = ExportDiaryToHealthUsecase(
      HealthExportRepository(healthService),
      ConfigRepository(configDataSource),
      intakeRepository,
      waterRepository,
      WeightLogRepository(WeightLogDataSource(provider)),
      provider,
    );

    ExportDiaryToHealthUsecase.clock = () => now;
    await configDataSource.setConfigHealthExportEnabled(true);
  });

  tearDown(() async {
    ExportDiaryToHealthUsecase.clock = DateTime.now;
    await Hive.close();
    await Hive.deleteFromDisk();
  });

  test('nothing is written until the user opts in', () async {
    await configDataSource.setConfigHealthExportEnabled(false);
    await intakeRepository.addIntake(_intake(id: 'a', at: now));

    expect(await usecase.exportNow(), 0);
    expect(healthService.replaced, isEmpty);
  });

  test(
    'the first run writes each recent day with what the diary holds',
    () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await intakeRepository.addIntake(
        _intake(id: 'b', at: now, type: IntakeTypeEntity.lunch, amount: 100),
      );
      await waterRepository.addEntry(
        WaterIntakeEntity(id: 'w', dateTime: now, amountMl: 250),
      );
      await intakeRepository.addIntake(_intake(id: 'c', at: yesterdayMorning));

      expect(await usecase.exportNow(), 2);

      final days = healthService.replaced;
      expect(days.map((day) => day.from).toList(), [today, yesterday]);
      expect(days.map((day) => day.to).toList(), [
        DateTime(2026, 5, 24),
        today,
      ]);
      final lunch = days[0].meals.singleWhere(
        (meal) => meal.slot == ExportedMealSlot.lunch,
      );
      expect(lunch.time, now);
      expect(lunch.name, 'Oats');
      expect(lunch.energyKcal, closeTo(380, 0.001));
      expect(lunch.fiberGram, closeTo(10, 0.001));
      expect(lunch.sodiumGram, closeTo(0.006, 0.000001));
      expect(days[0].water.single.millilitres, 250);
      expect(days[1].water, isEmpty);

      final config = await configDataSource.getConfig();
      expect(config.healthExportedDays!.keys, ['2026-05-23', '2026-05-22']);
      expect(config.healthLastExportAt, now);
    },
  );

  test('a value the food does not give is left out, a real 0 is not', () async {
    await intakeRepository.addIntake(
      _intake(id: 'q', at: now, meal: _quickAdd),
    );
    await intakeRepository.addIntake(
      _intake(id: 'e', at: yesterdayMorning, meal: MealEntity.empty()),
    );

    await usecase.exportNow();

    final quick = healthService.replaced.first.meals.single;
    expect(quick.energyKcal, closeTo(100, 0.001));
    expect(quick.fatGram, 0);
    expect(quick.carbsGram, isNull);
    expect(quick.proteinGram, isNull);
    expect(quick.hasNutrients, isTrue);
    final unknown = healthService.replaced.last.meals.single;
    expect(unknown.energyKcal, isNull);
    expect(unknown.fatGram, isNull);
    expect(unknown.hasNutrients, isFalse);
  });

  /// [_oats] with [nutriments] in place of its own.
  MealEntity food(MealNutrimentsEntity nutriments) => MealEntity(
    code: 'typo',
    name: 'Typo',
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: 'g',
    servingSize: null,
    nutriments: nutriments,
    source: MealSourceEntity.custom,
  );

  group('the further nutrients', () {
    test('are written in grams, whatever unit the app keeps them in', () async {
      await intakeRepository.addIntake(
        _intake(id: 'a', at: now, amount: 200, meal: _salmon()),
      );
      await usecase.exportNow();

      final nutrients = healthService.held.single.nutrients;
      // 200 g of what the food gives per 100 g.
      for (final (nutrient, grams) in [
        (ExportedNutrient.monounsaturatedFat, 8.0),
        (ExportedNutrient.polyunsaturatedFat, 7.0),
        (ExportedNutrient.transFat, 0.2),
        // Kept in milligrams.
        (ExportedNutrient.cholesterol, 0.110),
        (ExportedNutrient.potassium, 0.720),
        (ExportedNutrient.magnesium, 0.054),
        (ExportedNutrient.calcium, 0.018),
        (ExportedNutrient.iron, 0.0016),
        (ExportedNutrient.zinc, 0.0008),
        (ExportedNutrient.phosphorus, 0.480),
        (ExportedNutrient.vitaminC, 0.0078),
        (ExportedNutrient.vitaminB6, 0.0012),
        (ExportedNutrient.niacin, 0.0174),
        // Kept in micrograms.
        (ExportedNutrient.vitaminA, 116e-6),
        (ExportedNutrient.vitaminD, 22e-6),
        (ExportedNutrient.vitaminB12, 6.4e-6),
      ]) {
        expect(
          nutrients[nutrient],
          closeTo(grams, grams * 1e-9),
          reason: nutrient.name,
        );
      }
      expect(nutrients, hasLength(ExportedNutrient.values.length));
    });

    test('are left out where the food does not give them, a real 0 is '
        'not', () async {
      await intakeRepository.addIntake(
        _intake(id: 'a', at: now, meal: _salmon(iron: null)),
      );
      await intakeRepository.addIntake(
        _intake(id: 'b', at: yesterdayMorning, meal: _salmon(iron: 0)),
      );
      await usecase.exportNow();

      final [today, yesterday] = healthService.replaced;
      expect(
        today.meals.single.nutrients,
        isNot(contains(ExportedNutrient.iron)),
      );
      expect(yesterday.meals.single.nutrients[ExportedNutrient.iron], 0);
    });

    test('are left out when the store cannot hold them, and cost neither the '
        'meal nor the day', () async {
      healthService.enforcesLimits = true;
      await intakeRepository.addIntake(
        // 101 g of iron.
        _intake(id: 'a', at: now, amount: 100, meal: _salmon(iron: 101000)),
      );
      expect(await usecase.exportNow(), 1);

      final nutrients = healthService.held.single.nutrients;
      expect(nutrients, isNot(contains(ExportedNutrient.iron)));
      expect(nutrients, contains(ExportedNutrient.zinc));
    });

    test('change a day when one of them does', () async {
      await intakeRepository.addIntake(
        _intake(id: 'a', at: now, meal: _salmon()),
      );
      await usecase.exportNow();
      expect(await usecase.exportNow(), 0);

      await intakeRepository.deleteIntake(
        _intake(id: 'a', at: now, meal: _salmon()),
      );
      await intakeRepository.addIntake(
        _intake(id: 'a', at: now, meal: _salmon(iron: 2)),
      );
      expect(await usecase.exportNow(), 1);
    });

    test('that are not allowed are left out, and follow once they are, on the '
        'days that have them', () async {
      healthService.writable = {ExportedNutrient.zinc};
      await intakeRepository.addIntake(
        _intake(id: 'a', at: now, meal: _salmon()),
      );
      await intakeRepository.addIntake(_intake(id: 'b', at: yesterdayMorning));
      expect(await usecase.exportNow(), 2);
      expect(healthService.replaced.first.meals.single.nutrients.keys, [
        ExportedNutrient.zinc,
      ]);
      expect(await usecase.exportNow(), 0);

      healthService.writable = {ExportedNutrient.zinc, ExportedNutrient.iron};
      expect(await usecase.exportNow(), 1);
      expect(healthService.replaced.last.from, today);
      expect(
        healthService.replaced.last.meals.single.nutrients.keys,
        unorderedEquals([ExportedNutrient.zinc, ExportedNutrient.iron]),
      );
    });

    test('leave the fields of a meal without any as they were', () {
      // Otherwise every day exported before them would be written again.
      final meal = ExportedMeal(
        slot: ExportedMealSlot.lunch,
        time: now,
        name: 'Oats',
        sodiumGram: 0.006,
      );
      expect(meal.fields, [
        'lunch',
        now.toIso8601String(),
        'Oats',
        ...List.filled(7, null),
        0.006,
      ]);
    });
  });

  test('a figure the health store cannot hold is left out, and costs neither '
      'its meal nor the rest of the day', () async {
    healthService.enforcesLimits = true;
    await intakeRepository.addIntake(
      _intake(id: 'a', at: today.add(const Duration(hours: 8))),
    );
    // 500 g of sodium per 100 g, typed as grams where milligrams belong,
    // next to a negative value and an impossible amount of energy.
    await intakeRepository.addIntake(
      _intake(
        id: 'typo',
        at: today.add(const Duration(hours: 9)),
        meal: food(
          const MealNutrimentsEntity(
            energyKcal100: 300000,
            carbohydrates100: -3,
            fat100: 7,
            proteins100: double.infinity,
            sugars100: 1,
            saturatedFat100: 300000,
            fiber100: double.nan,
            sodium100: 500000,
          ),
        ),
      ),
    );
    await intakeRepository.addIntake(
      _intake(id: 'b', at: today.add(const Duration(hours: 10))),
    );
    await waterRepository.addEntry(
      WaterIntakeEntity(id: 'w', dateTime: now, amountMl: 250),
    );

    expect(await usecase.exportNow(), 1);

    expect(healthService.held, hasLength(3));
    expect(healthService.replaced.single.water, hasLength(1));
    final typo = healthService.held.singleWhere((meal) => meal.name == 'Typo');
    expect(typo.energyKcal, isNull);
    expect(typo.carbsGram, isNull);
    expect(typo.proteinGram, isNull);
    expect(typo.fiberGram, isNull);
    expect(typo.saturatedFatGram, isNull);
    expect(typo.sodiumGram, isNull);
    expect(typo.fatGram, closeTo(3.5, 0.001));
    expect(typo.sugarGram, closeTo(0.5, 0.001));
    expect(await usecase.exportNow(), 0);
  });

  test('a figure at the limit of the health store is kept', () async {
    healthService.enforcesLimits = true;
    await intakeRepository.addIntake(
      _intake(
        id: 'limit',
        at: now,
        amount: 100,
        meal: food(
          const MealNutrimentsEntity(
            energyKcal100: 100000,
            carbohydrates100: 100000,
            fat100: 0,
            proteins100: 100000,
            sugars100: 100000,
            saturatedFat100: 100000,
            fiber100: 100000,
            sodium100: 100000,
          ),
        ),
      ),
    );

    expect(await usecase.exportNow(), 1);
    final meal = healthService.held.single;
    expect(meal.energyKcal, 100000);
    expect(meal.carbsGram, 100000);
    expect(meal.fatGram, 0);
    expect(meal.sodiumGram, 100);
  });

  test('water the health store cannot hold does not cost the day', () async {
    healthService.enforcesLimits = true;
    for (final (index, amount) in [-250, 100001, 100000, 250].indexed) {
      await waterRepository.addEntry(
        WaterIntakeEntity(id: '$index', dateTime: now, amountMl: amount),
      );
    }

    expect(await usecase.exportNow(), 1);
    expect([
      for (final water in healthService.replaced.single.water)
        water.millilitres,
    ], unorderedEquals([100000, 250]));
  });

  test('an extra meal the user named is exported as a snack (#1562)', () async {
    final extra = IntakeTypeEntity.extra('Second breakfast');
    await intakeRepository.addIntake(_intake(id: 'a', at: now, type: extra));
    // Added from the calendar, so it has a date and no time.
    await intakeRepository.addIntake(
      _intake(id: 'b', at: DateTime.utc(2026, 5, 22), type: extra),
    );
    await intakeRepository.addIntake(
      _intake(id: 'c', at: yesterdayMorning, type: IntakeTypeEntity.breakfast),
    );

    expect(await usecase.exportNow(), 2);

    expect(healthService.heldTimes, [
      yesterdayMorning,
      yesterday.add(const Duration(hours: 16)),
      now,
    ]);
    expect(
      healthService.held.where((meal) => meal.slot == ExportedMealSlot.snack),
      hasLength(2),
    );
  });

  test('an unchanged diary costs no platform call', () async {
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    await usecase.exportNow();

    expect(await usecase.exportNow(), 0);
    expect(healthService.replaced, hasLength(1));
    expect(healthService.permissionChecks, 1);
  });

  test('a missing grant stops the pass before anything is deleted', () async {
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    await usecase.exportNow();
    final recorded = (await configDataSource.getConfig()).healthExportedDays;

    healthService.permitted = false;
    await intakeRepository.addIntake(_intake(id: 'b', at: now));
    await expectLater(
      usecase.exportNow(),
      throwsA(isA<HealthExportPermissionException>()),
    );
    expect(await usecase.exportIfDue(), 0);

    // The day keeps what it held, and is not marked as half written.
    expect(healthService.held, hasLength(1));
    expect(healthService.replaced, hasLength(1));
    expect((await configDataSource.getConfig()).healthExportedDays, recorded);

    healthService.permitted = true;
    expect(await usecase.exportNow(), 1);
    expect(healthService.held, hasLength(2));
  });

  test('a grant taken back mid-pass costs no further day', () async {
    await intakeRepository.addIntake(_intake(id: 'c', at: yesterdayMorning));
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    await usecase.exportNow();
    await intakeRepository.updateIntake('c', {'amount': 80.0});
    await intakeRepository.updateIntake('a', {'amount': 80.0});

    healthService.onReplace = () async {
      healthService.permitted = false;
      throw StateError('refused');
    };
    await expectLater(
      usecase.exportNow(),
      throwsA(isA<HealthExportPermissionException>()),
    );
    expect(healthService.heldTimes, [yesterdayMorning]);
  });

  test('a missing grant stops a move before the old window goes', () async {
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    await usecase.exportNow();
    await configDataSource.setConfigDayStartOffset(4, 0);
    healthService.permitted = false;

    await expectLater(
      usecase.exportNow(),
      throwsA(isA<HealthExportPermissionException>()),
    );
    expect(healthService.held, hasLength(1));
  });

  test('an old window cleared by a move that was cut short is not taken for '
      'written when the boundary goes back', () async {
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    await usecase.exportNow();

    await configDataSource.setConfigDayStartOffset(4, 0);
    healthService.failAfterClear = true;
    await usecase.exportIfDue();
    expect(healthService.held, isEmpty, reason: 'setup');

    healthService.failAfterClear = false;
    await configDataSource.setConfigDayStartOffset(0, 0);
    await usecase.exportNow();
    expect(healthService.heldTimes, [now]);
  });

  test('an edit rewrites only its day', () async {
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    await intakeRepository.addIntake(_intake(id: 'c', at: yesterdayMorning));
    await usecase.exportNow();
    await intakeRepository.updateIntake('c', {'amount': 80.0});

    expect(await usecase.exportNow(), 1);
    final rewrite = healthService.replaced.last;
    expect(rewrite.from, yesterday);
    expect(rewrite.meals.single.energyKcal, closeTo(304, 0.001));
  });

  test("deleting a day's last entry clears it once", () async {
    final intake = _intake(id: 'c', at: yesterdayMorning);
    await intakeRepository.addIntake(intake);
    await usecase.exportNow();
    await intakeRepository.deleteIntake(intake);

    expect(await usecase.exportNow(), 1);
    final cleared = healthService.replaced.last;
    expect(cleared.from, yesterday);
    expect(cleared.meals, isEmpty);
    // Remembered as cleared, so the next run leaves it alone.
    expect(await usecase.exportNow(), 0);
    expect(healthService.replaced, hasLength(2));
  });

  test(
    "a date-only entry is placed at its meal's hour inside the day",
    () async {
      // The diary calendar stamps the cell itself, as a UTC midnight.
      await intakeRepository.addIntake(
        _intake(
          id: 'a',
          at: DateTime.utc(2026, 5, 22),
          type: IntakeTypeEntity.dinner,
        ),
      );
      await usecase.exportNow();

      final meal = healthService.replaced.single.meals.single;
      expect(meal.time, DateTime(2026, 5, 22, 19));
    },
  );

  test(
    'a day boundary moves the window and the day an entry files under',
    () async {
      await configDataSource.setConfigDayStartOffset(4, 0);
      // 01:00 today is still yesterday under a 04:00 boundary.
      await intakeRepository.addIntake(
        _intake(id: 'a', at: DateTime(2026, 5, 23, 1)),
      );
      await usecase.exportNow();

      final day = healthService.replaced.single;
      expect(day.from, DateTime(2026, 5, 22, 4));
      expect(day.to, DateTime(2026, 5, 23, 4));
      expect(day.meals.single.time, DateTime(2026, 5, 23, 1));
    },
  );

  test('days older than the backfill are left alone', () async {
    await intakeRepository.addIntake(
      _intake(id: 'old', at: now.subtract(const Duration(days: 40))),
    );

    expect(await usecase.exportNow(), 0);
    expect(healthService.replaced, isEmpty);
  });

  test('an entry still in the future waits for its time', () async {
    final later = now.add(const Duration(hours: 1));
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    await intakeRepository.addIntake(_intake(id: 'b', at: later));
    await waterRepository.addEntry(
      WaterIntakeEntity(id: 'w', dateTime: later, amountMl: 250),
    );
    expect(await usecase.exportNow(), 1);
    expect(healthService.replaced.single.meals.map((m) => m.time), [now]);
    expect(healthService.replaced.single.water, isEmpty);

    // The first run after it is due brings the day back with it.
    ExportDiaryToHealthUsecase.clock = () => later;
    expect(await usecase.exportNow(), 1);
    expect(healthService.replaced.last.meals.map((m) => m.time), [now, later]);
    expect(healthService.replaced.last.water.single.millilitres, 250);
  });

  test('a day another profile wrote is rewritten for this one', () async {
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    await usecase.exportNow();
    // Same diary box and opt-in, as the fake shares them; only the owner
    // differs, and that is enough to replace the day.
    provider.activeProfileId = 'profile-b';

    expect(await usecase.exportNow(), 1);
    expect(healthService.replaced, hasLength(2));
  });

  test('a boundary change clears the old windows before rewriting', () async {
    await intakeRepository.addIntake(
      _intake(id: 'a', at: DateTime.utc(2026, 5, 22)),
    );
    await usecase.exportNow();
    await configDataSource.setConfigDayStartOffset(9, 0);

    expect(await usecase.exportNow(), 1);
    final cleared = healthService.replaced[1];
    expect(cleared.from, DateTime(2026, 5, 22));
    expect(cleared.to, DateTime(2026, 5, 23));
    expect(cleared.meals, isEmpty);
    final rewritten = healthService.replaced[2];
    expect(rewritten.from, DateTime(2026, 5, 22, 9));
    expect(rewritten.meals.single.time, DateTime(2026, 5, 22, 9));
  });

  test(
    'a boundary change rewrites a day a failed pass had already moved',
    () async {
      final early = DateTime(2026, 5, 23, 1);
      await intakeRepository.addIntake(_intake(id: 'c', at: yesterdayMorning));
      await intakeRepository.addIntake(_intake(id: 'early', at: early));
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await usecase.exportNow();

      // 01:00 moves to yesterday; yesterday is rewritten, today is refused.
      await configDataSource.setConfigDayStartOffset(4, 0);
      healthService.refuseFrom = DateTime(2026, 5, 23, 4);
      await expectLater(usecase.exportNow(), throwsStateError);

      // The retry clears today's old window again, taking 01:00 from the
      // yesterday already written, so yesterday has to be written again.
      healthService.refuseFrom = null;
      await usecase.exportNow();
      expect(healthService.heldTimes, [yesterdayMorning, early, now]);
    },
  );

  test(
    'a boundary change writes an entry it moves to a day past the backfill',
    () async {
      final aged = DateTime(2026, 4, 1, 1);
      await intakeRepository.addIntake(_intake(id: 'aged', at: aged));
      ExportDiaryToHealthUsecase.clock = () => DateTime(2026, 4, 2, 12);
      await usecase.exportNow();

      // Weeks later 01:00 on 1 April files under 31 March, a day the
      // backfill no longer reaches.
      ExportDiaryToHealthUsecase.clock = () => now;
      await configDataSource.setConfigDayStartOffset(4, 0);
      await usecase.exportNow();

      expect(healthService.heldTimes, [aged]);
      // Both days are on record, so the next run writes nothing.
      expect(await usecase.exportNow(), 0);
    },
  );

  test('a profile switch mid-write waits for the day to settle', () async {
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    late Future<int> incoming;
    healthService.onReplace = () async {
      healthService.onReplace = null;
      provider.activeProfileId = 'profile-b';
      incoming = usecase.exportNow();
      // Room for an overlapping pass to clear and write the same day.
      await pumpEventQueue();
    };

    await usecase.exportNow();
    expect(await incoming, 1);
    expect(healthService.held, hasLength(1));
  });

  test('an edit during a pass gets a fresh pass of its own', () async {
    await intakeRepository.addIntake(_intake(id: 'c', at: yesterdayMorning));
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    late Future<int> second;
    healthService.onReplace = () async {
      healthService.onReplace = null;
      // While yesterday is written, today changes and the app is paused.
      await intakeRepository.updateIntake('a', {'amount': 80.0});
      second = usecase.exportNow();
    };

    expect(await usecase.exportNow(), 2);
    expect(await second, 1);
    final rewrite = healthService.replaced.last;
    expect(rewrite.from, today);
    expect(rewrite.meals.single.energyKcal, closeTo(304, 0.001));
  });

  test('switching the export off mid-run stops the remaining days', () async {
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    await intakeRepository.addIntake(_intake(id: 'c', at: yesterdayMorning));
    healthService.onReplace = () =>
        configDataSource.setConfigHealthExportEnabled(false);

    expect(await usecase.exportNow(), 1);
    expect(healthService.replaced, hasLength(1));
    expect(healthService.replaced.single.from, today);

    // The day already written is on record, so switching back on writes
    // only the one the pass never reached.
    healthService.onReplace = null;
    await configDataSource.setConfigHealthExportEnabled(true);
    expect(await usecase.exportNow(), 1);
    expect(healthService.replaced.last.from, yesterday);
  });

  group('switching the export back on', () {
    Future<void> switchOffThenOn() async {
      await configDataSource.setConfigHealthExportEnabled(false);
      await usecase.rewriteRecentDays();
      await configDataSource.setConfigHealthExportEnabled(true);
    }

    test('writes the recent days again, as the user may have deleted them in '
        'the health app', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await intakeRepository.addIntake(_intake(id: 'c', at: yesterdayMorning));
      await usecase.exportNow();
      healthService.held.clear();

      await switchOffThenOn();

      expect(await usecase.exportNow(), 2);
      expect(healthService.heldTimes, [yesterdayMorning, now]);
      expect(await usecase.exportNow(), 0);
    });

    test('leaves days past the backfill and days it cleared alone', () async {
      final aged = DateTime(2026, 4, 1, 9);
      await intakeRepository.addIntake(_intake(id: 'aged', at: aged));
      ExportDiaryToHealthUsecase.clock = () => DateTime(2026, 4, 2, 12);
      await usecase.exportNow();
      ExportDiaryToHealthUsecase.clock = () => now;
      final cleared = _intake(id: 'c', at: yesterdayMorning);
      await intakeRepository.addIntake(cleared);
      await usecase.exportNow();
      await intakeRepository.deleteIntake(cleared);
      await usecase.exportNow();
      final before = (await configDataSource.getConfig()).healthExportedDays;

      await switchOffThenOn();

      expect((await configDataSource.getConfig()).healthExportedDays, before);
      expect(await usecase.exportNow(), 0);
    });

    test('still clears the window a day was written in before the boundary '
        'moved', () async {
      final early = yesterday.add(const Duration(hours: 1));
      await intakeRepository.addIntake(_intake(id: 'early', at: early));
      await usecase.exportNow();
      await configDataSource.setConfigDayStartOffset(4, 0);

      await switchOffThenOn();
      await usecase.exportNow();

      expect(healthService.heldTimes, [early]);
    });

    test('waits for the pass in flight, which would write over its '
        'marks', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      final gate = Completer<void>();
      healthService.onReplace = () => gate.future;
      final running = usecase.exportNow();
      await pumpEventQueue();
      var marked = false;
      final marking = usecase.rewriteRecentDays().then((_) => marked = true);
      await pumpEventQueue();
      expect(marked, isFalse);

      gate.complete();
      await running;
      await marking;
      healthService.onReplace = null;
      expect(await usecase.exportNow(), 1);
    });

    test('has nothing to do for a first export', () async {
      await usecase.rewriteRecentDays();
      expect(
        (await configDataSource.getConfig()).healthExportedDays ?? const {},
        isEmpty,
      );
    });
  });

  test('a refused day is retried on the next run', () async {
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    healthService.refuse = true;

    await expectLater(usecase.exportNow(), throwsStateError);

    healthService.refuse = false;
    expect(await usecase.exportNow(), 1);
  });

  test('a refused day does not hold back the days after it', () async {
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    await intakeRepository.addIntake(_intake(id: 'c', at: yesterdayMorning));
    // Days are written newest first, so today is refused before yesterday
    // is reached.
    healthService.refuseFrom = today;

    await expectLater(usecase.exportNow(), throwsStateError);
    expect([for (final r in healthService.replaced) r.from], [yesterday]);
    // The pass did not finish cleanly, so it is not reported as the last
    // export.
    expect((await configDataSource.getConfig()).healthLastExportAt, isNull);

    healthService.refuseFrom = null;
    expect(await usecase.exportNow(), 1);
    expect(healthService.replaced.last.from, today);
  });

  test(
    'a rewrite that fails partway is redone after the edit is undone',
    () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await usecase.exportNow();
      await intakeRepository.updateIntake('a', {'amount': 80.0});
      // The store clears the day, then refuses the write.
      healthService.onReplace = () async {
        healthService.onReplace = null;
        throw StateError('refused');
      };
      await expectLater(usecase.exportNow(), throwsStateError);
      expect(healthService.held, isEmpty);

      // Back to what was last written in full: the day still has to be
      // written again, as the store no longer holds it.
      await intakeRepository.updateIntake('a', {'amount': 50.0});
      expect(await usecase.exportNow(), 1);
      expect(healthService.held, hasLength(1));
    },
  );

  test('a write that lands as the profile switches back is recorded', () async {
    await intakeRepository.addIntake(_intake(id: 'a', at: now));
    await usecase.exportNow();
    // Profile B takes the day; the user is back on A before B's pass ends.
    provider.activeProfileId = 'profile-b';
    healthService.onReplace = () async {
      healthService.onReplace = null;
      provider.activeProfileId = 'test-profile';
    };
    await usecase.exportNow();

    // The store holds B's write, so A has to take the day back.
    expect(await usecase.exportNow(), 1);
    expect(healthService.replaced, hasLength(3));
  });

  test('a day another profile cleared past the backfill is restored', () async {
    final aged = DateTime(2026, 4, 1, 9);
    final entry = _intake(id: 'aged', at: aged);
    await intakeRepository.addIntake(entry);
    ExportDiaryToHealthUsecase.clock = () => DateTime(2026, 4, 2, 12);
    await usecase.exportNow();

    // Weeks later profile B, which has nothing on that day, clears it.
    ExportDiaryToHealthUsecase.clock = () => now;
    provider.activeProfileId = 'profile-b';
    await intakeRepository.deleteIntake(entry);
    await usecase.exportNow();
    expect(healthService.held, isEmpty);

    // Back on A, whose diary still has the entry.
    provider.activeProfileId = 'test-profile';
    await intakeRepository.addIntake(entry);
    expect(await usecase.exportNow(), 1);
    expect(healthService.heldTimes, [aged]);
  });

  test('a boundary clear cut short is redone under the old boundary', () async {
    await intakeRepository.addIntake(_intake(id: 'c', at: yesterdayMorning));
    await usecase.exportNow();

    // The old window is cleared, then the export is switched off before
    // the day is written under the new boundary.
    await configDataSource.setConfigDayStartOffset(4, 0);
    healthService.onReplace = () async {
      healthService.onReplace = null;
      await configDataSource.setConfigHealthExportEnabled(false);
    };
    await usecase.exportNow();
    expect(healthService.held, isEmpty);

    // Back on, under the boundary the day was last written with.
    await configDataSource.setConfigHealthExportEnabled(true);
    await configDataSource.setConfigDayStartOffset(0, 0);
    await usecase.exportNow();
    expect(healthService.heldTimes, [yesterdayMorning]);
  });

  test('a move of many days goes on where the last pass stopped', () async {
    final times = [for (var i = 0; i < 20; i++) DateTime(2026, 5, 23 - i, 9)];
    for (final (index, time) in times.indexed) {
      await intakeRepository.addIntake(_intake(id: '$index', at: time));
    }
    await usecase.exportNow();
    expect(healthService.held, hasLength(20));

    // Fewer calls a pass than there are days to clear, let alone rewrite.
    await configDataSource.setConfigDayStartOffset(4, 0);
    var passes = 0;
    var fewestHeld = 20;
    while (true) {
      healthService.budget = 10;
      passes++;
      try {
        await usecase.exportNow();
        break;
      } on StateError {
        fewestHeld = min(fewestHeld, healthService.held.length);
        expect(passes, lessThan(10), reason: 'the move makes no progress');
      }
    }

    // Two calls a day, one to clear and one to write.
    expect(passes, 4);
    // Only the days in hand are missing meanwhile, not the whole history.
    expect(fewestHeld, greaterThanOrEqualTo(18));
    expect(healthService.heldTimes, times.reversed);
    healthService.budget = null;
    expect(await usecase.exportNow(), 0);
  });

  test('a meal logged today is written before the request quota is spent on '
      'older days', () async {
    for (var i = 1; i <= 20; i++) {
      await intakeRepository.addIntake(
        _intake(id: '$i', at: DateTime(2026, 5, 23 - i, 9)),
      );
    }
    await usecase.exportNow();

    await configDataSource.setConfigDayStartOffset(4, 0);
    await intakeRepository.addIntake(_intake(id: 'today', at: now));
    healthService.budget = 10;
    await expectLater(usecase.exportNow(), throwsStateError);

    expect(healthService.heldTimes, contains(now));
  });

  test('a move cut short at any call ends up complete', () async {
    // One entry either side of the new boundary each day, so every old
    // window reaches into two new ones.
    final times = [
      for (var day = 18; day <= 22; day++) ...[
        DateTime(2026, 5, day, 1),
        DateTime(2026, 5, day, 9),
      ],
    ];
    for (final (index, time) in times.indexed) {
      await intakeRepository.addIntake(_intake(id: '$index', at: time));
    }
    await usecase.exportNow();

    // Each round moves the boundary and cuts the move short one call later,
    // then the boundary goes back before the export is on again.
    // Odd steps end after the call, even ones between its clear and writes,
    // as an app that is killed there does.
    for (var step = 2; step <= 21; step++) {
      final cut = step ~/ 2;
      await configDataSource.setConfigDayStartOffset(4, 0);
      var calls = 0;
      healthService.onReplace = () async {
        if (++calls == cut) {
          await configDataSource.setConfigHealthExportEnabled(false);
          if (step.isEven) throw StateError('killed');
        }
      };
      await usecase.exportIfDue();
      healthService.onReplace = null;
      await configDataSource.setConfigHealthExportEnabled(true);

      if (step % 3 == 0) await configDataSource.setConfigDayStartOffset(0, 0);
      await usecase.exportNow();
      expect(healthService.heldTimes, times, reason: 'step $step');
      await configDataSource.setConfigDayStartOffset(0, 0);
      await usecase.exportNow();
      expect(healthService.heldTimes, times, reason: 'back, step $step');
    }
  });

  test(
    'a cleared day a boundary change moves an entry from stays on record',
    () async {
      final aged = DateTime(2026, 4, 1, 1);
      final entry = _intake(id: 'aged', at: aged);
      await intakeRepository.addIntake(entry);
      ExportDiaryToHealthUsecase.clock = () => DateTime(2026, 4, 2, 12);
      await usecase.exportNow();

      // Profile B, with nothing on that day, clears it, then moves the
      // boundary so that 01:00 on 1 April files under 31 March.
      ExportDiaryToHealthUsecase.clock = () => now;
      provider.activeProfileId = 'profile-b';
      await intakeRepository.deleteIntake(entry);
      await usecase.exportNow();
      await configDataSource.setConfigDayStartOffset(4, 0);
      await usecase.exportNow();

      // Back on A, whose entry is now on a day nobody has written.
      provider.activeProfileId = 'test-profile';
      await intakeRepository.addIntake(entry);
      await usecase.exportNow();
      expect(healthService.heldTimes, [aged]);
    },
  );

  test(
    'a day written in another time zone is cleared where it was written',
    () async {
      await intakeRepository.addIntake(_intake(id: 'c', at: yesterdayMorning));
      await usecase.exportNow();

      // As if written seven hours further east: the record names the absolute
      // window it was written in, and the store's sample sits inside that
      // window but outside the one the day has here.
      final written = healthService.replaced.single;
      final shift = const Duration(hours: 7);
      final record = (await configDataSource.getConfig())
          .healthExportedDays!['2026-05-22']!;
      final hash = record.substring(0, record.lastIndexOf('@'));
      await configDataSource.setConfigHealthExportedDay(
        '2026-05-22',
        '$hash@${written.from.subtract(shift).millisecondsSinceEpoch}'
            '-${written.to.subtract(shift).millisecondsSinceEpoch}',
      );
      healthService.held
        ..clear()
        ..add(
          ExportedMeal(
            slot: ExportedMealSlot.breakfast,
            time: written.from.subtract(const Duration(hours: 3)),
          ),
        );

      await intakeRepository.updateIntake('c', {'amount': 80.0});
      await usecase.exportNow();
      expect(healthService.heldTimes, [yesterdayMorning]);
    },
  );

  test(
    'a window moved by days still finds the day its entry moved to',
    () async {
      // Weeks old, so only the record of where it was written brings it back.
      final aged = DateTime(2026, 4, 4, 0, 15);
      await intakeRepository.addIntake(_intake(id: 'aged', at: aged));
      // Written under 1 April, in a window a large time-zone move and a
      // boundary change put days away from that date's window here.
      final oldFrom = DateTime(2026, 4, 3, 12);
      final oldTo = DateTime(2026, 4, 4, 12);
      await configDataSource.setConfigHealthExportedDay(
        '2026-04-01',
        'hash@${oldFrom.millisecondsSinceEpoch}-${oldTo.millisecondsSinceEpoch}',
      );
      healthService.held.add(
        ExportedMeal(slot: ExportedMealSlot.breakfast, time: aged),
      );

      await usecase.exportNow();
      expect(healthService.heldTimes, [aged]);
    },
  );

  test(
    'a day a boundary clear reached is found again after a cut-short pass',
    () async {
      // 01:00 on 2 April files under 1 April with a 04:00 boundary.
      final aged = DateTime(2026, 4, 2, 1);
      await intakeRepository.addIntake(_intake(id: 'aged', at: aged));
      await configDataSource.setConfigDayStartOffset(4, 0);
      ExportDiaryToHealthUsecase.clock = () => DateTime(2026, 4, 3, 12);
      await usecase.exportNow();

      // Weeks later the boundary goes back to midnight, moving it to 2 April.
      // The old window is cleared, then the export is switched off before
      // 2 April is written.
      ExportDiaryToHealthUsecase.clock = () => now;
      await configDataSource.setConfigDayStartOffset(0, 0);
      healthService.onReplace = () async {
        await configDataSource.setConfigHealthExportEnabled(false);
      };
      await usecase.exportNow();
      expect(healthService.held, isEmpty);

      healthService.onReplace = null;
      await configDataSource.setConfigHealthExportEnabled(true);
      await usecase.exportNow();
      expect(healthService.heldTimes, [aged]);
    },
  );

  Future<Map<String, String>> recorded() async =>
      (await configDataSource.getConfig()).healthExportedDays ?? const {};

  group('clearing what a profile exported', () {
    tearDown(() {
      ExportDiaryToHealthUsecase.clearTimeout = const Duration(seconds: 15);
    });

    test('removes its days in one call and switches the export off', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await intakeRepository.addIntake(_intake(id: 'c', at: yesterdayMorning));
      await usecase.exportNow();
      healthService.replaced.clear();

      expect(await usecase.clearProfile('test-profile'), isTrue);

      expect(healthService.held, isEmpty);
      final cleared = healthService.replaced.single;
      expect(cleared.from, yesterday);
      expect(cleared.to, DateTime(2026, 5, 24));
      expect(cleared.meals, isEmpty);
      expect((await recorded()).values, everyElement(startsWith('empty@')));
      expect((await configDataSource.getConfig()).healthExportEnabled, isFalse);

      // A resume during the wipe must not write the diary back.
      expect(await usecase.exportNow(), 0);
      expect(healthService.held, isEmpty);
    });

    test('days with a gap between them leave the gap alone', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await intakeRepository.addIntake(
        _intake(id: 'old', at: DateTime(2026, 5, 10, 9)),
      );
      await usecase.exportNow();
      healthService.replaced.clear();

      expect(await usecase.clearProfile('test-profile'), isTrue);
      expect(healthService.replaced.map((r) => (r.from, r.to)), [
        (DateTime(2026, 5, 10), DateTime(2026, 5, 11)),
        (today, DateTime(2026, 5, 24)),
      ]);
    });

    test('clears a day where it was written, not where it is now', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await usecase.exportNow();
      healthService.replaced.clear();
      await configDataSource.setConfigDayStartOffset(4, 0);

      expect(await usecase.clearProfile('test-profile'), isTrue);
      expect(healthService.replaced.single.from, today);
      expect(healthService.held, isEmpty);
    });

    test("leaves another profile's days and its export alone", () async {
      await intakeRepository.addIntake(_intake(id: 'c', at: yesterdayMorning));
      await usecase.exportNow();
      final before = await recorded();
      healthService.replaced.clear();

      expect(await usecase.clearProfile('profile-b'), isTrue);

      expect(healthService.replaced, isEmpty);
      expect(await recorded(), before);
      expect((await configDataSource.getConfig()).healthExportEnabled, isTrue);
    });

    test('a profile that exports too gets its own days back', () async {
      // Past the backfill by the time profile B exports, so only the record
      // can bring the day back.
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await usecase.exportNow();
      provider.activeProfileId = 'profile-b';
      ExportDiaryToHealthUsecase.clock = () => DateTime(2026, 8, 1, 12);

      expect(await usecase.clearProfile('test-profile'), isTrue);
      expect(healthService.held, isEmpty);
      expect(await usecase.exportNow(), 1);
      expect(healthService.heldTimes, [now]);
    });

    test('a profile that never exported costs no platform call', () async {
      expect(await usecase.clearProfile('test-profile'), isTrue);
      expect(healthService.replaced, isEmpty);
    });

    test('a refusal is reported and the days stay on record', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await intakeRepository.addIntake(
        _intake(id: 'old', at: DateTime(2026, 5, 10, 9)),
      );
      await usecase.exportNow();
      final before = await recorded();
      healthService.refuseFrom = DateTime(2026, 5, 10);

      expect(await usecase.clearProfile('test-profile'), isFalse);

      // The other day still goes.
      expect(healthService.heldTimes, [DateTime(2026, 5, 10, 9)]);
      final after = await recorded();
      // Still this profile's, in the same window, but not as written in
      // full: a refusal may come after part of the day is gone.
      expect(
        after['2026-05-10'],
        'test-profile/pending@${before['2026-05-10']!.split('@').last}',
      );
      expect(after['2026-05-23'], startsWith('empty@'));

      healthService.refuseFrom = null;
      expect(await usecase.clearProfile('test-profile'), isTrue);
      expect(healthService.held, isEmpty);
    });

    test('a store that never answers does not hold the caller', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await usecase.exportNow();
      final answer = Completer<void>();
      healthService.onReplace = () => answer.future;
      ExportDiaryToHealthUsecase.clearTimeout = const Duration(
        milliseconds: 20,
      );

      expect(await usecase.clearProfile('test-profile'), isFalse);

      // Let the call end before the boxes close.
      answer.complete();
      await pumpEventQueue();
    });

    test('waits for the day a running pass has in hand', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await intakeRepository.addIntake(_intake(id: 'c', at: yesterdayMorning));
      late Future<bool> clearing;
      healthService.onReplace = () async {
        healthService.onReplace = null;
        clearing = usecase.clearProfile('test-profile');
        // Room for a clear that did not wait to run before the write.
        await pumpEventQueue();
      };

      expect(await usecase.exportNow(), 1);
      expect(await clearing, isTrue);
      expect(healthService.held, isEmpty);
    });

    test('an app suspended during a clear does not report it as '
        'unfinished', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await usecase.exportNow();
      ExportDiaryToHealthUsecase.clearTimeout = const Duration(
        milliseconds: 120,
      );
      final deleting = Completer<void>();
      healthService.onReplace = () {
        deleting.complete();
        return Future.delayed(const Duration(milliseconds: 150));
      };
      final cleared = usecase.clearProfile('test-profile');
      await deleting.future;
      // Nothing runs until both the answer and the limit are overdue.
      sleep(const Duration(milliseconds: 250));
      expect(await cleared, isTrue);
    });

    for (final killed in [false, true]) {
      test('a clear ${killed ? 'the app is killed in' : 'refused partway'} '
          'does not leave the day recorded as written', () async {
        await intakeRepository.addIntake(_intake(id: 'a', at: now));
        await usecase.exportNow();
        final never = Completer<void>();
        if (killed) {
          healthService.onReplace = () => never.future;
          ExportDiaryToHealthUsecase.clearTimeout = const Duration(
            milliseconds: 20,
          );
        } else {
          healthService.failAfterClear = true;
        }
        expect(await usecase.clearProfile('test-profile'), isFalse);
        expect(healthService.held, isEmpty, reason: 'setup');

        // The same diary is still there, or restored, and is exported again
        // by a fresh start of the app.
        healthService.onReplace = null;
        healthService.failAfterClear = false;
        await configDataSource.setConfigHealthExportEnabled(true);
        await ExportDiaryToHealthUsecase(
          HealthExportRepository(healthService),
          ConfigRepository(configDataSource),
          intakeRepository,
          waterRepository,
          WeightLogRepository(WeightLogDataSource(provider)),
          provider,
        ).exportNow();
        expect(healthService.heldTimes, [now]);
      });
    }

    test("a profile that exported nothing does not wait for another's "
        'pass', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      final gate = Completer<void>();
      healthService.onReplace = () => gate.future;
      final pass = usecase.exportNow();
      await pumpEventQueue();
      ExportDiaryToHealthUsecase.clearTimeout = const Duration(
        milliseconds: 50,
      );

      expect(await usecase.clearProfile('profile-b'), isTrue);

      gate.complete();
      expect(await pass, 1);
    });

    test('its own first pass is waited for, though nothing is on record '
        'yet', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      final gate = Completer<void>();
      healthService.permissionsAsked = () => gate.future;
      final pass = usecase.exportNow();
      await pumpEventQueue();
      expect(await recorded(), isEmpty, reason: 'setup');

      // The pass is past its check of the switch, and writes the day.
      final cleared = usecase.clearProfile('test-profile');
      await pumpEventQueue();
      gate.complete();
      expect(await pass, 1);
      expect(await cleared, isTrue);
      expect(healthService.held, isEmpty);
    });

    test("a day another profile's refused export left in place still counts "
        'as exported', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await usecase.exportNow();
      provider.activeProfileId = 'profile-b';
      healthService.refuse = true;
      expect(await usecase.exportIfDue(), 0);
      expect(healthService.held, hasLength(1), reason: 'setup');

      expect(await usecase.clearProfile('test-profile'), isFalse);
      expect(await usecase.clearProfile('profile-b'), isFalse);

      healthService.refuse = false;
      expect(await usecase.clearProfile('test-profile'), isTrue);
      expect(healthService.held, isEmpty);
    });

    test('a day another profile has taken over in full is no longer '
        'this one\'s', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await usecase.exportNow();
      provider.activeProfileId = 'profile-b';
      healthService.refuse = true;
      await usecase.exportIfDue();
      healthService.refuse = false;
      expect(await usecase.exportNow(), 1);
      healthService.replaced.clear();

      expect(await usecase.clearProfile('test-profile'), isTrue);
      expect(healthService.replaced, isEmpty);
      expect(healthService.held, hasLength(1));
    });

    test('a day the cleared window reached into is found again', () async {
      // 01:00 on 2 April files under 1 April with a 04:00 boundary, and
      // under 2 April, which was never written, once that is midnight.
      final aged = DateTime(2026, 4, 2, 1);
      await intakeRepository.addIntake(_intake(id: 'aged', at: aged));
      await configDataSource.setConfigDayStartOffset(4, 0);
      ExportDiaryToHealthUsecase.clock = () => DateTime(2026, 4, 3, 12);
      await usecase.exportNow();
      ExportDiaryToHealthUsecase.clock = () => now;
      await configDataSource.setConfigDayStartOffset(0, 0);

      expect(await usecase.clearProfile('test-profile'), isTrue);

      // Another profile with an entry there, long past the backfill.
      provider.activeProfileId = 'profile-b';
      await configDataSource.setConfigHealthExportEnabled(true);
      await usecase.exportNow();
      expect(healthService.heldTimes, [aged]);
    });
  });

  group('a store that stopped answering', () {
    late Completer<void> answer;

    setUp(() => answer = Completer<void>());

    test('ends the pass at once and leaves later ones free to run', () async {
      for (final day in [20, 21, 22]) {
        await intakeRepository.addIntake(
          _intake(id: 'day-$day', at: DateTime(2026, 5, day, 12)),
        );
      }
      healthService.silentUntil = answer.future;

      await expectLater(
        usecase.exportNow(),
        throwsA(isA<HealthStoreSilentException>()),
      );
      // Only the day in hand was touched.
      expect(
        (await recorded()).values.where((r) => r.contains('/pending@')),
        hasLength(1),
      );

      healthService.silentUntil = null;
      expect(await usecase.exportNow(), 3);
      expect(healthService.held, hasLength(3));
    });

    test('and then does what it was asked long ago has its day written '
        'again', () async {
      await intakeRepository.addIntake(_intake(id: 'old', at: now));
      healthService.silentUntil = answer.future;
      await usecase.exportIfDue();
      healthService.silentUntil = null;
      final later = now.subtract(const Duration(hours: 1));
      await intakeRepository.addIntake(_intake(id: 'new', at: later));
      await usecase.exportNow();
      expect(healthService.heldTimes, [later, now]);

      // The old write takes effect over the new one.
      answer.complete();
      await pumpEventQueue();
      expect(healthService.heldTimes, [now], reason: 'setup');

      expect(await usecase.exportNow(), 1);
      expect(healthService.heldTimes, [later, now]);
    });

    test('may still write a day that was cleared since, and the clear says '
        'so', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      healthService.silentUntil = answer.future;
      await usecase.exportIfDue();
      healthService.silentUntil = null;
      expect(await usecase.clearProfile('test-profile'), isFalse);
      // Nothing is left on record, and the write is still to come.
      expect(await usecase.clearProfile('test-profile'), isFalse);
      expect(await usecase.clearProfile('profile-b'), isTrue);

      answer.complete();
      await pumpEventQueue();
      expect(healthService.held, hasLength(1), reason: 'setup');

      expect(await usecase.clearProfile('test-profile'), isTrue);
      expect(healthService.held, isEmpty);
    });

    test('and then writes a day in the window it had before is cleared in '
        'both', () async {
      // 01:00 on 24 May: the 23rd while the day starts at 04:00.
      final early = DateTime(2026, 5, 24, 1);
      ExportDiaryToHealthUsecase.clock = () => DateTime(2026, 5, 24, 12);
      await intakeRepository.addIntake(_intake(id: 'noon', at: now));
      healthService.silentUntil = answer.future;
      await usecase.exportIfDue();
      healthService.silentUntil = null;
      await configDataSource.setConfigDayStartOffset(4, 0);
      await intakeRepository.addIntake(_intake(id: 'early', at: early));
      await usecase.exportNow();
      expect(healthService.heldTimes, [now, early], reason: 'setup');

      answer.complete();
      await pumpEventQueue();
      expect(await usecase.clearProfile('test-profile'), isTrue);
      expect(healthService.held, isEmpty);
    });

    test('while it was only clearing the day leaves nothing to warn '
        'of', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      healthService
        ..silentUntil = answer.future
        ..silentInDelete = true;
      await usecase.exportIfDue();
      healthService.silentUntil = null;

      // That call never ends, and nothing was asked to be written after it.
      expect(await usecase.clearProfile('test-profile'), isTrue);
      expect(healthService.held, isEmpty);
    });

    test('has its day marked once a profile switch is over', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      healthService.silentUntil = answer.future;
      await usecase.exportIfDue();
      healthService.silentUntil = null;
      await usecase.exportNow();

      // A switch holds this lock, and has no config box to read meanwhile.
      final switched = Completer<void>();
      final switching = withTrackedDayLock(() => switched.future);
      answer.complete();
      await pumpEventQueue();
      expect((await recorded()).values.single, isNot(contains('/pending@')));

      switched.complete();
      await switching;
      await pumpEventQueue();
      expect((await recorded()).values.single, contains('/pending@'));
    });

    test('and then clears a day written since has it written again', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      await usecase.exportNow();
      healthService.silentUntil = answer.future;
      expect(await usecase.clearProfile('test-profile'), isFalse);
      healthService.silentUntil = null;

      provider.activeProfileId = 'profile-b';
      await configDataSource.setConfigHealthExportEnabled(true);
      await usecase.exportNow();
      expect(healthService.held, hasLength(1));

      answer.complete();
      await pumpEventQueue();
      expect(healthService.held, isEmpty, reason: 'setup');
      await usecase.exportNow();
      expect(healthService.held, hasLength(1));
    });

    test('waits for the pass in flight before it marks its day', () async {
      await intakeRepository.addIntake(_intake(id: 'a', at: now));
      healthService.silentUntil = answer.future;
      await usecase.exportIfDue();
      healthService.silentUntil = null;

      // It ends while the next pass is writing the same day, which would
      // otherwise put its own fingerprint over the mark.
      final writing = Completer<void>();
      healthService.onReplace = () => writing.future;
      final pass = usecase.exportNow();
      await pumpEventQueue();
      answer.complete();
      await pumpEventQueue();
      writing.complete();
      await pass;
      await pumpEventQueue();

      expect((await recorded()).values.single, contains('/pending@'));
      healthService.onReplace = null;
      expect(await usecase.exportNow(), 1);
    });
  });
}
