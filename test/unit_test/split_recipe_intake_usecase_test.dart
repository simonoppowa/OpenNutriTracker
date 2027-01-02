import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/split_recipe_intake_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// #1264: a logged recipe is replaced by entries for its ingredients.

MealEntity _food(
  String name, {
  double? kcal,
  double? carbs,
  double? fat,
  double? protein,
  double? iron,
  double? copper,
  String? unit = 'g',
  MealSourceEntity source = MealSourceEntity.custom,
}) => MealEntity(
  code: 'code-$name',
  name: name,
  url: null,
  mealQuantity: null,
  mealUnit: unit,
  servingQuantity: null,
  servingUnit: null,
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: kcal,
    carbohydrates100: carbs,
    fat100: fat,
    proteins100: protein,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
    iron100: iron,
    copper100: copper,
  ),
  source: source,
);

RecipeIngredientEntity _ingredient(MealEntity meal, double grams) =>
    RecipeIngredientEntity(
      snapshotMeal: meal,
      amount: grams,
      unit: 'g',
      convertedAmountG: grams,
    );

final _oats = _food('Oats', kcal: 370, carbs: 60, fat: 7, protein: 13, iron: 4);
final _milk = _food(
  'Milk',
  kcal: 64,
  carbs: 4.8,
  fat: 3.5,
  protein: 3.3,
  unit: 'ml',
);

/// Makes Hive itself fail while it writes this entry.
class _Unwritable extends IntakeDBO {
  _Unwritable(IntakeDBO dbo)
    : super(
        id: dbo.id,
        unit: dbo.unit,
        amount: dbo.amount,
        type: dbo.type,
        meal: dbo.meal,
        dateTime: dbo.dateTime,
      );

  @override
  double get amount => throw const FileSystemException('disk full');
}

/// Fails the writes, or the deletes of the entries, the test names.
class _FailingIntakeRepository extends IntakeRepository {
  _FailingIntakeRepository(super.source);

  bool failAdd = false;
  bool failRestore = false;
  final failDeleteOf = <String>{};

  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async {
    if (failRestore) throw const FileSystemException('disk full');
    await super.addIntake(intakeEntity);
  }

  @override
  Future<void> upsertAllIntakeDBOs(List<IntakeDBO> intakeDBOs) async {
    if (failAdd) {
      await super.upsertAllIntakeDBOs([intakeDBOs.first]);
      throw const FileSystemException('disk full');
    }
    await super.upsertAllIntakeDBOs(intakeDBOs);
  }

  @override
  Future<void> deleteIntake(IntakeEntity intakeEntity) async {
    if (failDeleteOf.contains(intakeEntity.id)) {
      throw const FileSystemException('disk full');
    }
    await super.deleteIntake(intakeEntity);
  }
}

/// Fails after the calories have changed, as a failed save leaves them.
class _FailingTrackedDay extends AddTrackedDayUsecase {
  _FailingTrackedDay(super.repository);

  bool fail = false;

  @override
  Future<void> addDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {
    if (fail) throw const FileSystemException('disk full');
    await super.addDayMacrosTracked(
      day,
      carbsTracked: carbsTracked,
      fatTracked: fatTracked,
      proteinTracked: proteinTracked,
    );
  }
}

void main() {
  late Directory dir;
  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> trackedDayBox;
  late FakeHiveDBProvider db;
  late _FailingIntakeRepository intakes;
  late RecipeRepository recipes;
  late _FailingTrackedDay addTrackedDay;
  late SplitRecipeIntakeUsecase usecase;

  final when = DateTime(2026, 5, 4, 12, 30);

  setUp(() async {
    registerHiveAdaptersOnce();
    dir = await Directory.systemTemp.createTemp('split_recipe_1264_');
    Hive.init(dir.path);
    intakeBox = await Hive.openBox<IntakeDBO>('intake');
    trackedDayBox = await Hive.openBox<TrackedDayDBO>('day');
    db = FakeHiveDBProvider(
      intakeBox: intakeBox,
      trackedDayBox: trackedDayBox,
      recipeBox: await Hive.openBox<RecipeDBO>('recipe'),
      configBox: await Hive.openBox<ConfigDBO>('config'),
    );
    intakes = _FailingIntakeRepository(IntakeDataSource(db));
    recipes = RecipeRepository(RecipeDataSource(db));
    final days = TrackedDayRepository(TrackedDayDataSource(db));
    addTrackedDay = _FailingTrackedDay(days);
    usecase = SplitRecipeIntakeUsecase(
      intakes,
      recipes,
      addTrackedDay,
      GetTrackedDayUsecase(days),
    );
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<RecipeEntity> saveRecipe(
    List<RecipeIngredientEntity> ingredients, {
    double? cookedWeight,
    int? servings,
  }) => SaveRecipeUseCase(recipes, ComputeRecipeNutritionUseCase()).save(
    RecipeEntity(
      id: 'recipe',
      name: 'Porridge',
      description: null,
      ingredients: ingredients,
      totalWeightG: cookedWeight ?? 0,
      aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      servingsCount: servings,
    ),
    totalWeightOverridden: cookedWeight != null,
  );

  /// Logs [grams] of [recipe] with its row, read back as the Diary does.
  Future<IntakeEntity> log(
    RecipeEntity recipe,
    double grams, {
    String unit = 'g',
    IntakeTypeEntity type = IntakeTypeEntity.lunch,
    DateTime? at,
  }) async {
    final day = at ?? when;
    final intake = IntakeEntity(
      id: 'logged',
      unit: unit,
      amount: grams,
      type: type,
      meal: recipe.toMealEntity(),
      dateTime: day,
    );
    await intakes.addIntake(intake);
    await addTrackedDay.addNewTrackedDay(day, 2000, 250, 70, 100);
    await addTrackedDay.addDayCaloriesTracked(day, intake.totalKcal);
    await addTrackedDay.addDayMacrosTracked(
      day,
      carbsTracked: intake.totalCarbsGram,
      fatTracked: intake.totalFatsGram,
      proteinTracked: intake.totalProteinsGram,
    );
    return (await intakes.getIntakeById('logged'))!;
  }

  List<IntakeEntity> stored() =>
      intakeBox.values.map(IntakeEntity.fromIntakeDBO).toList();

  double sum(
    Iterable<IntakeEntity> entries,
    double Function(IntakeEntity) of,
  ) => entries.fold(0, (total, entry) => total + of(entry));

  void expectSameTotals(Iterable<IntakeEntity> entries, IntakeEntity old) {
    expect(sum(entries, (e) => e.totalKcal), closeTo(old.totalKcal, 1e-9));
    expect(
      sum(entries, (e) => e.totalCarbsGram),
      closeTo(old.totalCarbsGram, 1e-9),
    );
    expect(
      sum(entries, (e) => e.totalFatsGram),
      closeTo(old.totalFatsGram, 1e-9),
    );
    expect(
      sum(entries, (e) => e.totalProteinsGram),
      closeTo(old.totalProteinsGram, 1e-9),
    );
  }

  group('preview', () {
    test('scales the ingredients by the logged weight', () async {
      final recipe = await saveRecipe([
        _ingredient(_oats, 100),
        _ingredient(_milk, 300),
      ]);
      final logged = await log(recipe, 200);

      final split = usecase.preview(logged)!;

      expect(split.entries.map((e) => e.meal.name), ['Oats', 'Milk']);
      expect(split.entries.map((e) => e.amount), [50, 150]);
      expect(split.entries.map((e) => e.unit), ['g', 'ml']);
      expect(split.keepsNutrition, isTrue);
      expectSameTotals(split.entries, logged);
    });

    test('scales by servings, which are logged as a weight', () async {
      final recipe = await saveRecipe([
        _ingredient(_oats, 100),
        _ingredient(_milk, 300),
      ], servings: 4);
      // 1 of 4 servings, stored as its 100 g.
      final logged = await log(recipe, 100, unit: 'serving');

      final split = usecase.preview(logged)!;

      expect(split.entries.map((e) => e.amount), [25, 75]);
      expect(split.entries.map((e) => e.unit), ['g', 'ml']);
      expectSameTotals(split.entries, logged);
    });

    test('scales by a cooked weight that is not the sum', () async {
      final recipe = await saveRecipe([
        _ingredient(_oats, 100),
        _ingredient(_milk, 300),
      ], cookedWeight: 320);
      final logged = await log(recipe, 160);

      final split = usecase.preview(logged)!;

      expect(split.entries.map((e) => e.amount), [50, 150]);
      expectSameTotals(split.entries, logged);
    });

    test('uses the cooked weight the entry was logged with', () async {
      final ingredients = [_ingredient(_oats, 100), _ingredient(_milk, 300)];
      final logged = await log(
        await saveRecipe(ingredients, cookedWeight: 320),
        160,
      );
      await saveRecipe(ingredients, cookedWeight: 250);

      final split = usecase.preview(logged)!;

      expect(split.entries.map((e) => e.amount), [50, 150]);
      expect(split.keepsNutrition, isTrue);
      expectSameTotals(split.entries, logged);
    });

    test('says so when the recipe has been edited since', () async {
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(_milk, 300)]),
        400,
      );
      await saveRecipe([_ingredient(_oats, 50), _ingredient(_milk, 300)]);

      final split = usecase.preview(logged)!;

      expect(split.keepsNutrition, isFalse);
      expect(split.original.totalKcal, closeTo(562, 1e-9));
      expect(split.totalKcal, closeTo(377, 1e-9));
    });

    test('says so when only a micronutrient differs', () async {
      final logged = await log(await saveRecipe([_ingredient(_oats, 100)]), 50);
      await saveRecipe([
        _ingredient(
          _food('Oats', kcal: 370, carbs: 60, fat: 7, protein: 13),
          100,
        ),
      ]);

      expect(usecase.preview(logged)!.keepsNutrition, isFalse);
    });

    // #1624: a recipe logged by 2.7.0 has no copper, the foods may by now.
    test('says so when copper differs, not when the entry has none', () async {
      for (final (loggedCopper, nowCopper, keeps) in [
        (null, 0.4, true),
        (0.4, 0.4, true),
        (0.4, 0.8, false),
        (0.4, null, false),
      ]) {
        MealEntity oats(double? copper) =>
            _food('Oats', kcal: 370, copper: copper);
        final recipe = await saveRecipe([_ingredient(oats(loggedCopper), 100)]);
        await intakeBox.clear();
        final logged = await log(recipe, 50);
        await saveRecipe([_ingredient(oats(nowCopper), 100)]);

        expect(
          usecase.preview(logged)!.keepsNutrition,
          keeps,
          reason: '$loggedCopper, then $nowCopper',
        );
      }
    });

    test('keeps unknown nutrients unknown', () async {
      final spice = _food('Spice');
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(spice, 5)]),
        105,
      );

      final split = usecase.preview(logged)!;

      expect(split.entries.last.meal.nutriments.energyKcal100, isNull);
      expect(split.keepsNutrition, isTrue);
      expectSameTotals(split.entries, logged);
    });

    test('keeps an ingredient without a known weight, at 0', () async {
      final logged = await log(
        await saveRecipe([
          _ingredient(_oats, 100),
          RecipeIngredientEntity(
            snapshotMeal: _milk,
            amount: 1,
            unit: 'serving',
            convertedAmountG: 0,
          ),
        ]),
        50,
      );

      final split = usecase.preview(logged)!;

      expect(split.entries.map((e) => e.amount), [50, 0]);
      expectSameTotals(split.entries, logged);
    });

    test('logs a food counted in servings as servings', () async {
      final bar = _food('Bar', kcal: 210).asCountedInServings();
      final logged = await log(
        await saveRecipe([
          _ingredient(_oats, 100),
          _ingredient(bar, 200),
        ], cookedWeight: 270),
        270,
      );

      final split = usecase.preview(logged)!;

      expect(split.entries.map((e) => (e.unit, e.amount)), [
        ('g', 100),
        (MealEntity.countedServingUnit, 200),
      ]);
      expect(split.totalKcal, closeTo(790, 1e-9));
    });

    test('keeps a food used twice as two entries', () async {
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(_oats, 50)]),
        150,
      );

      final split = usecase.preview(logged)!;

      expect(split.entries.map((e) => e.amount), [100, 50]);
      expect(split.entries.map((e) => e.id).toSet(), hasLength(2));
    });

    test('is not offered when the ingredients are not known', () async {
      final recipe = await saveRecipe([_ingredient(_oats, 100)]);
      final logged = await log(recipe, 50);
      expect(usecase.preview(logged), isNotNull);

      IntakeEntity withMeal(MealEntity meal, {double amount = 50}) =>
          IntakeEntity(
            id: 'other',
            unit: 'g',
            amount: amount,
            type: IntakeTypeEntity.lunch,
            meal: meal,
            dateTime: when,
          );
      MealEntity recipeMeal({String? code = 'recipe', String? weight}) =>
          MealEntity(
            code: code,
            name: 'Porridge',
            url: null,
            mealQuantity: weight,
            mealUnit: 'g',
            servingQuantity: null,
            servingUnit: null,
            servingSize: null,
            nutriments: recipe.aggregatedNutrimentsPer100,
            source: MealSourceEntity.recipe,
          );

      // A food, whatever its code.
      expect(usecase.preview(withMeal(_oats)), isNull);
      // No code, or one of no saved recipe.
      expect(
        usecase.preview(withMeal(recipeMeal(code: null, weight: '100'))),
        isNull,
      );
      expect(
        usecase.preview(withMeal(recipeMeal(code: 'gone', weight: '100'))),
        isNull,
      );
      // No usable weight of the whole recipe, so no known share.
      for (final weight in [null, '', 'abc', '0', '-5', 'NaN', 'Infinity']) {
        expect(
          usecase.preview(withMeal(recipeMeal(weight: weight))),
          isNull,
          reason: '$weight',
        );
      }
      // No usable amount.
      for (final amount in [0.0, -1.0, double.nan, double.infinity]) {
        expect(
          usecase.preview(withMeal(recipeMeal(weight: '100'), amount: amount)),
          isNull,
          reason: '$amount',
        );
      }
      // Deleted since.
      await recipes.deleteRecipe('recipe');
      expect(usecase.preview(logged), isNull);
    });

    test('is not offered for a recipe stored without ingredients', () async {
      final recipe = await saveRecipe([_ingredient(_oats, 100)]);
      final logged = await log(recipe, 50);
      await recipes.saveRecipe(recipe.copyWith(ingredients: const []));

      expect(usecase.preview(logged), isNull);
    });
  });

  group('split', () {
    test('replaces the entry, on its day, meal and time', () async {
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(_milk, 300)]),
        200,
        type: IntakeTypeEntity.dinner,
      );

      expect(await usecase.split(usecase.preview(logged)!), isTrue);

      final entries = stored();
      expect(entries.map((e) => e.meal.name), ['Oats', 'Milk']);
      expect(entries.map((e) => e.type).toSet(), {IntakeTypeEntity.dinner});
      expect(entries.map((e) => e.dateTime).toSet(), {when});
      expectSameTotals(entries, logged);
      expect(
        trackedDayBox.values.single.caloriesTracked,
        closeTo(logged.totalKcal, 1e-9),
      );
    });

    test('moves the day total when the recipe was edited', () async {
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(_milk, 300)]),
        400,
      );
      await saveRecipe([_ingredient(_oats, 50), _ingredient(_milk, 300)]);

      await usecase.split(usecase.preview(logged)!);

      final row = trackedDayBox.values.single;
      final entries = stored();
      expect(row.caloriesTracked, closeTo(377, 1e-9));
      expect(
        row.carbsTracked,
        closeTo(sum(entries, (e) => e.totalCarbsGram), 1e-9),
      );
      expect(
        row.fatTracked,
        closeTo(sum(entries, (e) => e.totalFatsGram), 1e-9),
      );
      expect(
        row.proteinTracked,
        closeTo(sum(entries, (e) => e.totalProteinsGram), 1e-9),
      );
    });

    test('moves the total of the day the Diary lists the entry on', () async {
      // Logged at 1:30, before the day starts at 4:00.
      await ConfigDataSource(db).setConfigDayStartOffsetHours(4);
      final night = DateTime(2026, 5, 5, 1, 30);
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(_milk, 300)]),
        400,
        at: night,
      );
      await saveRecipe([_ingredient(_oats, 50), _ingredient(_milk, 300)]);

      expect(await usecase.split(usecase.preview(logged)!), isTrue);

      expect(stored().map((e) => e.dateTime).toSet(), {night});
      final row = trackedDayBox.values.single;
      expect(row.day, DateTime(2026, 5, 4));
      expect(
        row.caloriesTracked,
        closeTo(sum(stored(), (e) => e.totalKcal), 1e-9),
      );
    });

    test('does nothing a second time', () async {
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(_milk, 300)]),
        200,
      );
      final split = usecase.preview(logged)!;

      final results = await Future.wait([
        usecase.split(split),
        usecase.split(usecase.preview(logged)!),
      ]);

      expect(results, [true, false]);
      expect(stored(), hasLength(2));
    });

    test('does nothing when the amount was changed in between', () async {
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(_milk, 300)]),
        200,
      );
      final split = usecase.preview(logged)!;
      await intakes.updateIntake('logged', {'amount': 100.0});

      expect(await usecase.split(split), isFalse);
      expect(stored().single.amount, 100);
    });

    test('does nothing once another profile is active', () async {
      final logged = await log(await saveRecipe([_ingredient(_oats, 100)]), 50);
      final split = usecase.preview(logged)!;

      final switching = withProfileSwitchLock(() async {});
      final result = usecase.split(split);
      await switching;

      expect(await result, isFalse);
      expect(stored().single.id, 'logged');
    });

    Future<void> expectUntouched(IntakeEntity logged) async {
      expect(stored().map((e) => e.id), ['logged']);
      expect(stored().single, logged);
      expect(stored().single.totalKcal, logged.totalKcal);
      final row = trackedDayBox.values.single;
      expect(row.caloriesTracked, closeTo(logged.totalKcal, 1e-9));
      expect(row.carbsTracked, closeTo(logged.totalCarbsGram, 1e-9));
      expect(row.fatTracked, closeTo(logged.totalFatsGram, 1e-9));
      expect(row.proteinTracked, closeTo(logged.totalProteinsGram, 1e-9));
    }

    test('leaves the entry when the new ones cannot all be stored', () async {
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(_milk, 300)]),
        200,
      );
      intakes.failAdd = true;

      await expectLater(
        usecase.split(usecase.preview(logged)!),
        throwsA(isA<FileSystemException>()),
      );
      await expectUntouched(logged);
    });

    test('leaves the entry when it cannot be removed', () async {
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(_milk, 300)]),
        200,
      );
      intakes.failDeleteOf.add('logged');

      await expectLater(
        usecase.split(usecase.preview(logged)!),
        throwsA(isA<FileSystemException>()),
      );
      await expectUntouched(logged);
    });

    test('says so when it could not undo everything', () async {
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(_milk, 300)]),
        400,
      );
      await saveRecipe([_ingredient(_oats, 50), _ingredient(_milk, 300)]);
      final split = usecase.preview(logged)!;
      addTrackedDay.fail = true;
      intakes.failDeleteOf.add(split.entries.first.id);

      await expectLater(
        usecase.split(split),
        throwsA(isA<RecipeSplitNotUndoneException>()),
      );
      // The rest is put back all the same.
      expect(stored().map((e) => e.meal.name).toSet(), {'Porridge', 'Oats'});
      final row = trackedDayBox.values.single;
      expect(row.caloriesTracked, closeTo(logged.totalKcal, 1e-9));
    });

    test('keeps the new entries when the old one cannot come back', () async {
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(_milk, 300)]),
        400,
      );
      await saveRecipe([_ingredient(_oats, 50), _ingredient(_milk, 300)]);
      addTrackedDay.fail = true;
      intakes.failRestore = true;

      await expectLater(
        usecase.split(usecase.preview(logged)!),
        throwsA(isA<RecipeSplitNotUndoneException>()),
      );
      expect(stored().map((e) => e.meal.name), ['Oats', 'Milk']);
    });

    test('can be split again after storage failed to change it', () async {
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(_milk, 300)]),
        200,
      );
      // Hive undoes a failed write or delete, but the entry it puts back no
      // longer knows its box.
      final key = intakeBox.keys.single;
      await expectLater(
        intakeBox.put(key, _Unwritable(intakeBox.get(key)!)),
        throwsA(isA<FileSystemException>()),
      );
      expect(intakeBox.get(key)!.isInBox, isFalse);

      expect(await usecase.split(usecase.preview(logged)!), isTrue);
      expect(stored().map((e) => e.meal.name), ['Oats', 'Milk']);
    });

    test('puts everything back when the day total cannot be saved', () async {
      final logged = await log(
        await saveRecipe([_ingredient(_oats, 100), _ingredient(_milk, 300)]),
        400,
      );
      await saveRecipe([_ingredient(_oats, 50), _ingredient(_milk, 300)]);
      addTrackedDay.fail = true;

      await expectLater(
        usecase.split(usecase.preview(logged)!),
        throwsA(isA<FileSystemException>()),
      );
      await expectUntouched(logged);
    });
  });
}
