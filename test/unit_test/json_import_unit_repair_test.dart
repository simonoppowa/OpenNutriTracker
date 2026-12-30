import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/core/utils/json_import_unit_repair.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_meal_payload.dart';
import 'package:opennutritracker/features/meal_detail/util/meal_quantity_converter.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// What the JSON import stored up to 2.7.0 for 4 [unit] of 400 kcal.
MealDBO _oldImport({
  String unit = 'oz',
  double amount = 4,
  double? servingSize,
  String? servingText,
  MealSourceDBO source = MealSourceDBO.custom,
  String? servingUnit,
  String? name,
}) => MealDBO(
  code: null,
  name: name ?? 'Food in $unit',
  brands: null,
  thumbnailImageUrl: null,
  mainImageUrl: null,
  url: null,
  mealQuantity: '$amount',
  mealUnit: unit,
  servingQuantity: servingSize,
  servingUnit: servingUnit ?? unit,
  servingSize: servingText ?? '$amount $unit',
  source: source,
  nutriments: MealNutrimentsDBO(
    energyKcal100: 400 * 100 / amount,
    carbohydrates100: 20 * 100 / amount,
    fat100: 10 * 100 / amount,
    proteins100: 40 * 100 / amount,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  dataVersion: 1,
);

IntakeDBO _intake(
  MealDBO meal, {
  String id = 'id',
  double amount = 4,
  String? unit,
}) => IntakeDBO(
  id: id,
  unit: unit ?? meal.mealUnit!,
  amount: amount,
  type: IntakeTypeDBO.lunch,
  meal: meal,
  dateTime: DateTime(2026, 5, 13),
  loggedUtcOffsetMinutes: 120,
);

double _kcal(IntakeDBO intake) => IntakeEntity.fromIntakeDBO(intake).totalKcal;

String _json(Map<String, dynamic> json) => jsonEncode(json);

void main() {
  group('a food an older version imported', () {
    MealEntity repaired(MealDBO old) =>
        MealEntity.fromMealDBO(JsonImportUnitRepair.repairMeal(old));

    test('in oz is logged with its energy again', () {
      final meal = repaired(_oldImport());

      expect(meal.mealUnit, 'g');
      expect(kcalForQuantity(4, 'oz', meal), closeTo(400, 1e-9));
      expect(kcalForQuantity(113.398, 'g', meal), closeTo(400, 1e-9));
      expect(kcalForQuantity(1, 'serving', meal), closeTo(400, 1e-9));
    });

    test('in oz has its energy as a recipe ingredient', () {
      final meal = repaired(_oldImport());
      final compute = ComputeRecipeNutritionUseCase();
      for (final (amount, unit) in [(4.0, 'oz'), (1.0, 'serving')]) {
        final grams = compute.convertAmountToGrams(
          amount: amount,
          unit: unit,
          servingQuantityG: meal.servingQuantity,
        )!;

        expect(
          grams * meal.nutriments.energyPerUnit!,
          closeTo(400, 1e-9),
          reason: '$amount $unit',
        );
      }
    });

    test('with a serving_size keeps its serving', () {
      final meal = repaired(_oldImport(servingSize: 2, servingText: '2 oz'));

      expect(meal.servingQuantity, closeTo(56.699, 1e-9));
      expect(kcalForQuantity(1, 'serving', meal), closeTo(200, 1e-9));
    });

    test('in fl oz becomes ml', () {
      final meal = repaired(_oldImport(unit: 'fl oz'));

      expect(meal.mealUnit, 'ml');
      expect(kcalForQuantity(4, 'fl.oz', meal), closeTo(400, 1e-9));
    });

    test('in pieces is counted in servings', () {
      final meal = repaired(_oldImport(unit: 'piece'));

      expect(meal.isCountedInServings, isTrue);
      expect(kcalForQuantity(4, 'serving', meal), closeTo(400, 1e-9));
    });
  });

  test('an entry in an extra meal stays in it (#1562)', () {
    final repaired = JsonImportUnitRepair.repairIntake(
      _intake(_oldImport())..extraMeal = 'Brunch',
    );

    expect(repaired.unit, 'g');
    expect(repaired.extraMeal, 'Brunch');
  });

  group('a stored food in a unit the app does not know', () {
    // Until now such a unit was read as g/ml, one to one, which was right for
    // a spelling of gram the list below lacks. Its unit would be overwritten,
    // so a wrong guess here could not be taken back.
    for (final unit in ['mystery', 'грамм сухой', '']) {
      test('"$unit" is left alone', () {
        final meal = _oldImport(unit: unit, amount: 150);
        final intake = _intake(meal, amount: 150);
        final favourite = FavouriteMealDBO(
          meal: meal,
          addedAt: DateTime(2026, 6),
        );

        expect(identical(JsonImportUnitRepair.repairMeal(meal), meal), isTrue);
        expect(
          identical(JsonImportUnitRepair.repairIntake(intake), intake),
          isTrue,
        );
        expect(
          identical(JsonImportUnitRepair.repairFavourite(favourite), favourite),
          isTrue,
        );
      });
    }

    for (final (unit, base) in [
      ('gr', 'g'),
      ('gm', 'g'),
      ('Gramm', 'g'),
      ('gramos', 'g'),
      ('grammi', 'g'),
      ('г', 'g'),
      ('克', 'g'),
      ('мл', 'ml'),
      ('毫升', 'ml'),
      ('cc', 'ml'),
    ]) {
      test('"$unit" keeps its amount in $base', () {
        final old = _intake(_oldImport(unit: unit, amount: 150), amount: 150);
        final repaired = JsonImportUnitRepair.repairIntake(old);

        expect(repaired.unit, base);
        expect(repaired.amount, closeTo(150, 1e-9));
        expect(_kcal(repaired), closeTo(400, 1e-9));
        expect(
          kcalForQuantity(150, base, MealEntity.fromMealDBO(repaired.meal)),
          closeTo(400, 1e-9),
        );
      });
    }

    for (final unit in ['piece', 'Slices', 'pcs', 'cup', 'Stück', 'Portion']) {
      test('"$unit" has no weight and is counted in servings', () {
        final meal = MealEntity.fromMealDBO(
          JsonImportUnitRepair.repairMeal(_oldImport(unit: unit)),
        );

        expect(meal.isCountedInServings, isTrue);
        expect(kcalForQuantity(4, 'serving', meal), closeTo(400, 1e-9));
      });
    }
  });

  group('foods the import did not write stay as they are', () {
    for (final (what, meal) in [
      ('an FDC product in oz', _oldImport(source: MealSourceDBO.fdc)),
      (
        'an Open Food Facts product in oz',
        _oldImport(source: MealSourceDBO.off),
      ),
      ('a recipe', _oldImport(source: MealSourceDBO.recipe)),
      ('a custom food in g', _oldImport(unit: 'g')),
      ('a custom food in ml', _oldImport(unit: 'ml')),
      ('a custom food in g/ml', _oldImport(unit: 'g/ml')),
      ('a Quick Add entry', _oldImport(unit: 'gml')),
      ('another serving text', _oldImport(servingText: '1 slice (30 g)')),
      ('no serving text', _oldImport(servingText: '')),
      ('another serving unit', _oldImport(servingUnit: 'g')),
      ('a size of 0', _oldImport(amount: 0)),
      ('a serving of 0', _oldImport(servingSize: 0, servingText: '0 oz')),
    ]) {
      test(what, () {
        final intake = _intake(meal);

        expect(identical(JsonImportUnitRepair.repairMeal(meal), meal), isTrue);
        expect(
          identical(JsonImportUnitRepair.repairIntake(intake), intake),
          isTrue,
        );
      });
    }

    test('and an ounce of an FDC product in oz is still 28.35 g', () {
      final meal = MealEntity.fromMealDBO(
        JsonImportUnitRepair.repairMeal(
          _oldImport(source: MealSourceDBO.fdc, amount: 100),
        ),
      );

      expect(kcalForQuantity(4, 'oz', meal), closeTo(4 * 113.398, 1e-9));
    });

    test('a missing unit or size', () {
      MealDBO without({String? mealUnit, String? mealQuantity}) => MealDBO(
        code: null,
        name: 'Soup',
        brands: null,
        thumbnailImageUrl: null,
        mainImageUrl: null,
        url: null,
        mealQuantity: mealQuantity,
        mealUnit: mealUnit,
        servingQuantity: null,
        servingUnit: mealUnit,
        servingSize: '$mealQuantity $mealUnit',
        source: MealSourceDBO.custom,
        nutriments: _oldImport().nutriments,
      );
      for (final meal in [
        without(mealQuantity: '4.0'),
        without(mealUnit: 'oz'),
        without(mealUnit: 'oz', mealQuantity: 'x'),
        without(mealUnit: 'oz', mealQuantity: 'NaN'),
      ]) {
        expect(identical(JsonImportUnitRepair.repairMeal(meal), meal), isTrue);
      }
    });
  });

  group('a diary entry of such a food', () {
    for (final unit in ['oz', 'kg', 'fl oz', 'piece']) {
      test('in $unit keeps its energy and everything else', () {
        final old = _intake(_oldImport(unit: unit));
        final repaired = JsonImportUnitRepair.repairIntake(old);

        expect(_kcal(repaired), closeTo(400, 1e-9));
        expect(repaired.unit, repaired.meal.servingUnit);
        expect(repaired.id, old.id);
        expect(repaired.type, old.type);
        expect(repaired.dateTime, old.dateTime);
        expect(repaired.loggedUtcOffsetMinutes, 120);
      });
    }

    test('logged again before the fix keeps the energy its day counted', () {
      final old = _intake(_oldImport(), amount: 113.398);

      expect(
        _kcal(JsonImportUnitRepair.repairIntake(old)),
        closeTo(_kcal(old), 1e-6),
      );
    });

    test('of amount 0 stays 0', () {
      final repaired = JsonImportUnitRepair.repairIntake(
        _intake(_oldImport(), amount: 0),
      );

      expect(repaired.meal.mealUnit, 'g');
      expect(repaired.amount, 0);
      expect(_kcal(repaired), 0);
    });

    test('is shared as grams', () {
      final payload = SharedMealPayload.fromIntakeList([
        IntakeEntity.fromIntakeDBO(
          JsonImportUnitRepair.repairIntake(_intake(_oldImport())),
        ),
      ]);
      final item = SharedMealPayload.fromJsonString(
        payload.toJsonString(),
      ).items.single;

      expect(item.amount, 113.4);
      expect(item.toMealEntity().mealUnit, 'g');
      expect(kcalForQuantity(4, 'oz', item.toMealEntity()), closeTo(400, 0.1));
    });

    test('is recognised in a JSON and a CSV backup too', () {
      for (final old in [
        _intake(_oldImport()),
        _intake(_oldImport(servingSize: 2, servingText: '2 oz')),
      ]) {
        final fromJson = IntakeDBO.fromJson(
          jsonDecode(jsonEncode(old.toJson())) as Map<String, dynamic>,
        );
        final fromCsv = CsvDataExporter.parseIntakesFromCsv(
          CsvDataExporter.intakesToCsv([old]),
        ).single;

        for (final read in [fromJson, fromCsv]) {
          final repaired = JsonImportUnitRepair.repairIntake(read);
          expect(repaired.meal.mealUnit, 'g');
          expect(_kcal(repaired), closeTo(400, 1e-9));
        }
      }
    });
  });

  group('ensureJsonImportUnitsRepaired', () {
    late Box<IntakeDBO> intakeBox;
    late Box<MealDBO> customMealBox;
    late Box<FavouriteMealDBO> favouriteBox;

    setUpAll(() {
      Hive.init('.');
      registerHiveAdaptersOnce();
    });

    setUp(() async {
      final tag = DateTime.now().microsecondsSinceEpoch;
      intakeBox = await Hive.openBox<IntakeDBO>('unit_repair_intake_$tag');
      customMealBox = await Hive.openBox<MealDBO>('unit_repair_custom_$tag');
      favouriteBox = await Hive.openBox<FavouriteMealDBO>(
        'unit_repair_favourite_$tag',
      );
    });

    tearDown(() async {
      await intakeBox.deleteFromDisk();
      await customMealBox.deleteFromDisk();
      await favouriteBox.deleteFromDisk();
    });

    test('repairs the diary, saved foods and favourites once', () async {
      final addedAt = DateTime(2026, 6);
      final grams = _oldImport(unit: 'g');
      await intakeBox.put('old', _intake(_oldImport(), id: 'old'));
      await intakeBox.put('grams', _intake(grams, id: 'grams'));
      await customMealBox.add(_oldImport());
      await customMealBox.add(grams);
      final favourite = FavouriteMealDBO(meal: _oldImport(), addedAt: addedAt);
      await favouriteBox.put(favourite.mealKey, favourite);
      final gramsBefore = _json(intakeBox.get('grams')!.toJson());
      final db = FakeHiveDBProvider(
        intakeBox: intakeBox,
        customMealBox: customMealBox,
        favouriteMealBox: favouriteBox,
      );

      await ensureJsonImportUnitsRepaired(db);

      expect(intakeBox.get('old')!.meal.mealUnit, 'g');
      expect(_kcal(intakeBox.get('old')!), closeTo(400, 1e-9));
      expect(_json(intakeBox.get('grams')!.toJson()), gramsBefore);
      expect(customMealBox.values.map((m) => m.mealUnit), ['g', 'g']);
      expect(
        kcalForQuantity(
          4,
          'oz',
          MealEntity.fromMealDBO(customMealBox.values.first),
        ),
        closeTo(400, 1e-9),
      );
      final starred = favouriteBox.get(favourite.mealKey)!;
      expect(starred.meal.mealUnit, 'g');
      expect(starred.addedAt, addedAt);

      final events = <BoxEvent>[];
      for (final box in [intakeBox, customMealBox, favouriteBox]) {
        final subscription = box.watch().listen(events.add);
        addTearDown(subscription.cancel);
      }
      await ensureJsonImportUnitsRepaired(db);
      await pumpEventQueue();

      expect(events, isEmpty, reason: 'a second launch writes nothing');
    });
  });
}
