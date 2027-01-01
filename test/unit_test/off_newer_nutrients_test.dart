import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/core/utils/off_micronutrient_repair.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_product_nutriments_dto.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_meal_payload.dart';
import 'package:opennutritracker/features/trends/domain/entity/trends_nutrient.dart';

import '../helpers/released_csv_reader.dart';

// #1624: thiamin, riboflavin, pantothenic acid, folate, vitamins E and K,
// copper, manganese and selenium, read from Open Food Facts.

/// The nine by their JSON key, each with a value of its own.
const _values = {
  'thiamin100': 0.31,
  'riboflavin100': 0.32,
  'pantothenicAcid100': 0.33,
  'folateTotal100': 34.0,
  'vitaminE100': 0.35,
  'vitaminK100': 3.6,
  'copper100': 0.37,
  'manganese100': 2.38,
  'selenium100': 39.0,
};

const _macros = {
  'energyKcal100': 250.0,
  'carbohydrates100': 40.0,
  'fat100': 2.0,
  'proteins100': 10.0,
  'sugars100': 1.0,
  'saturatedFat100': 0.5,
  'fiber100': 7.0,
  'niacin100': 4.0,
};

MealNutrimentsDBO _dbo([Map<String, dynamic> newer = _values]) =>
    MealNutrimentsDBO.fromJson({..._macros, ...newer});

MealNutrimentsEntity _entity([Map<String, dynamic> newer = _values]) =>
    MealNutrimentsEntity.fromMealNutrimentsDBO(_dbo(newer));

/// The nine of [n] by JSON key.
Map<String, dynamic> _newerOf(MealNutrimentsEntity n) => {
  for (final MapEntry(:key, :value)
      in MealNutrimentsDBO.fromProductNutrimentsEntity(n).toJson().entries)
    if (_values.containsKey(key)) key: value,
};

final _allUnknown = {for (final key in _values.keys) key: null};

MealNutrimentsEntity _off(Map<String, dynamic> json) =>
    MealNutrimentsEntity.fromOffNutriments(
      OFFProductNutrimentsDTO.fromJson(json),
    );

MealEntity _meal(
  MealNutrimentsEntity nutriments, {
  MealSourceEntity source = MealSourceEntity.off,
}) => MealEntity(
  code: '4000000000001',
  name: 'Bread',
  url: null,
  mealQuantity: '500',
  mealUnit: 'g',
  servingQuantity: 50,
  servingUnit: 'g',
  servingSize: '50 g',
  nutriments: nutriments,
  source: source,
  detailed: true,
);

IntakeDBO _intake(MealNutrimentsDBO nutriments, {int? dataVersion = 1}) =>
    IntakeDBO(
      id: 'i',
      unit: 'g',
      amount: 80,
      type: IntakeTypeDBO.breakfast,
      meal: MealDBO(
        code: '4000000000001',
        name: 'Bread',
        brands: null,
        thumbnailImageUrl: null,
        mainImageUrl: null,
        url: null,
        mealQuantity: '500',
        mealUnit: 'g',
        servingQuantity: 50,
        servingUnit: 'g',
        servingSize: '50 g',
        source: MealSourceDBO.off,
        nutriments: nutriments,
        dataVersion: dataVersion,
      ),
      dateTime: DateTime(2026, 12, 30, 8),
    );

/// The nutriments as 2.7.0 writes and reads them: fields 0 to 23 only.
class _Adapter270 extends TypeAdapter<MealNutrimentsDBO> {
  static final _keys = [
    for (final key in _dbo().toJson().keys)
      if (!_values.containsKey(key)) key,
  ];

  @override
  final typeId = 3;

  @override
  MealNutrimentsDBO read(BinaryReader reader) {
    final fields = <int, dynamic>{
      for (var n = reader.readByte(); n > 0; n--)
        reader.readByte(): reader.read(),
    };
    return MealNutrimentsDBO.fromJson({
      for (final (i, key) in _keys.indexed) key: fields[i],
    });
  }

  @override
  void write(BinaryWriter writer, MealNutrimentsDBO obj) {
    final json = obj.toJson();
    writer.writeByte(_keys.length);
    for (final (i, key) in _keys.indexed) {
      writer
        ..writeByte(i)
        ..write(json[key]);
    }
  }
}

void main() {
  test('the list of newer keys names exactly the nine', () {
    expect(MealNutrimentsDBO.keysNewerThan270, _values.keys.toSet());
    expect(_dbo().toJson().keys, containsAll(_values.keys));
  });

  group('from Open Food Facts', () {
    // The `_100g` values of barcode 0073472001202 on 2026-12-30, all with
    // `_unit: "g"`.
    test('grams become the unit the app shows', () {
      final n = _off({
        'vitamin-b1_100g': 0.000294117647058824,
        'vitamin-b2_100g': 0.000147058823529412,
        'pantothenic-acid_100g': 0.000735294117647059,
        'vitamin-b9_100g': 0.0000441176470588235,
        'folates_100g': 0.0000147058823529412,
        'vitamin-e_100g': 0.000588235294117647,
        'vitamin-k_100g': 0.00000294117647058824,
        'copper_100g': 0.000294117647058824,
        'manganese_100g': 0.00235294117647059,
        'selenium_100g': 0.0000382352941176471,
      });

      expect(n.thiamin100, closeTo(0.294, 1e-3));
      expect(n.riboflavin100, closeTo(0.147, 1e-3));
      expect(n.pantothenicAcid100, closeTo(0.735, 1e-3));
      expect(n.folateTotal100, closeTo(14.7, 0.1));
      expect(n.vitaminE100, closeTo(0.588, 1e-3));
      expect(n.vitaminK100, closeTo(2.94, 0.01));
      expect(n.copper100, closeTo(0.294, 1e-3));
      expect(n.manganese100, closeTo(2.35, 0.01));
      expect(n.selenium100, closeTo(38.2, 0.1));
    });

    test('folic acid and K1 do not stand in for folate and vitamin K', () {
      final n = _off({
        'vitamin-b9_100g': 0.0002,
        'phylloquinone_100g': 0.00001,
      });

      expect(n.folateTotal100, isNull);
      expect(n.vitaminK100, isNull);
    });

    const keys = {
      'vitamin-b1_100g': 'thiamin100',
      'vitamin-b2_100g': 'riboflavin100',
      'pantothenic-acid_100g': 'pantothenicAcid100',
      'folates_100g': 'folateTotal100',
      'vitamin-e_100g': 'vitaminE100',
      'vitamin-k_100g': 'vitaminK100',
      'copper_100g': 'copper100',
      'manganese_100g': 'manganese100',
      'selenium_100g': 'selenium100',
    };

    for (final (what, value) in [
      ('missing', null),
      ('0', 0),
      ('0.0', 0.0),
      ('"0"', '0'),
      ('negative', -0.0003),
      ('text', 'traces'),
      ('empty text', ''),
      ('NaN', 'NaN'),
      ('Infinity', 'Infinity'),
      ('thousands of grams', 30000),
      // Milligrams typed as grams, seen on real products.
      ('2 g', 2),
    ]) {
      test('$what is unknown for all nine', () {
        final n = _off({for (final key in keys.keys) key: value});

        expect(_newerOf(n), _allUnknown);
        expect(n.hasMicronutrientData, isFalse);
      });
    }

    test('one unusable value leaves the others alone', () {
      final n = _off({
        'iron_100g': 0.002,
        'manganese_100g': 13.27199,
        'copper_100g': 0.0003,
        'selenium_100g': 0,
      });

      expect(n.iron100, closeTo(2, 1e-9));
      expect(n.manganese100, isNull);
      expect(n.copper100, closeTo(0.3, 1e-9));
      expect(n.selenium100, isNull);
    });

    // A whole daily value in each gram: 100 times the FDA's, per 100 g.
    for (final (key, limit) in [
      ('vitamin-b1_100g', 0.12),
      ('vitamin-b2_100g', 0.13),
      ('pantothenic-acid_100g', 0.5),
      ('folates_100g', 0.04),
      ('vitamin-e_100g', 1.5),
      ('vitamin-k_100g', 0.012),
      ('copper_100g', 0.09),
      ('manganese_100g', 0.23),
      ('selenium_100g', 0.0055),
    ]) {
      test('$key is read up to $limit g', () {
        expect(_newerOf(_off({key: limit * 0.999}))[keys[key]], isNotNull);
        expect(_newerOf(_off({key: limit * 1.001}))[keys[key]], isNull);
      });
    }

    test('a number sent as text is read', () {
      expect(_off({'copper_100g': '0.0004'}).copper100, closeTo(0.4, 1e-9));
    });
  });

  group('copies keep all nine', () {
    test('entity to stored food and back', () {
      expect(_newerOf(_entity()), _values);
    });

    test('scaled, as a recipe logged by the serving is', () {
      expect(
        _newerOf(_entity().scaledBy(2)),
        _values.map((key, value) => MapEntry(key, value * 2)),
      );
      expect(_newerOf(_entity(const {}).scaledBy(2)), _allUnknown);
    });

    test('one of them alone counts as micronutrient data', () {
      expect(_entity(const {}).hasMicronutrientData, isTrue); // niacin
      for (final key in _values.keys) {
        final n = MealNutrimentsEntity.fromMealNutrimentsDBO(
          MealNutrimentsDBO.fromJson({key: 1.0}),
        );
        expect(n.hasMicronutrientData, isTrue, reason: key);
      }
    });

    test('a stored NaN or infinity reads as unknown', () {
      for (final broken in [double.nan, double.infinity]) {
        expect(
          _newerOf(_entity({for (final key in _values.keys) key: broken})),
          _allUnknown,
        );
      }
    });

    test('Trends reads each from its own field', () {
      final n = _entity();
      expect(TrendsNutrient.thiamin.per100(n), 0.31);
      expect(TrendsNutrient.riboflavin.per100(n), 0.32);
      expect(TrendsNutrient.pantothenicAcid.per100(n), 0.33);
      expect(TrendsNutrient.folateTotal.per100(n), 34);
      expect(TrendsNutrient.vitaminE.per100(n), 0.35);
      expect(TrendsNutrient.vitaminK.per100(n), 3.6);
      expect(TrendsNutrient.copper.per100(n), 0.37);
      expect(TrendsNutrient.manganese.per100(n), 2.38);
      expect(TrendsNutrient.selenium.per100(n), 39);
    });

    test('Trends offers folate and vitamin K with the food page only', () {
      List<TrendsNutrient> offered(bool showMicronutrients) =>
          TrendsNutrient.visible(
            visibility: const {'selenium': false},
            showMicronutrients: showMicronutrients,
          );

      expect(offered(false), contains(TrendsNutrient.copper));
      expect(offered(false), isNot(contains(TrendsNutrient.folateTotal)));
      expect(offered(false), isNot(contains(TrendsNutrient.vitaminK)));
      expect(offered(true), contains(TrendsNutrient.folateTotal));
      expect(offered(true), contains(TrendsNutrient.vitaminK));
      expect(offered(true), isNot(contains(TrendsNutrient.selenium)));
    });

    test('the repair of rows from 2.3.0 does not scale them', () {
      final repaired = OffMicronutrientRepair.repairMeal(
        _intake(_dbo(), dataVersion: null).meal,
      );
      final n = MealNutrimentsEntity.fromMealNutrimentsDBO(repaired.nutriments);

      expect(n.niacin100, 4000);
      expect(_newerOf(n), _values);
    });
  });

  group('recipes', () {
    MealNutrimentsEntity compute(
      List<(MealNutrimentsEntity, double)> ingredients, {
      double? weight,
    }) => ComputeRecipeNutritionUseCase().compute([
      for (final (nutriments, grams) in ingredients)
        RecipeIngredientEntity(
          snapshotMeal: _meal(nutriments),
          amount: grams,
          unit: 'g',
          convertedAmountG: grams,
        ),
    ], totalWeightOverride: weight).perHundredG;

    test('all ingredients known: the weighted sum', () {
      final n = compute([
        (_entity(), 100),
        (_entity(_values.map((k, v) => MapEntry(k, v * 3))), 300),
      ]);

      for (final MapEntry(:key, :value) in _values.entries) {
        expect(_newerOf(n)[key], closeTo(value * 2.5, 1e-9), reason: key);
      }
    });

    test('one unknown ingredient leaves the recipe unknown', () {
      for (final order in [
        [(_entity(), 100.0), (_entity(const {}), 5.0)],
        [(_entity(const {}), 5.0), (_entity(), 100.0)],
      ]) {
        final n = compute(order);
        expect(_newerOf(n), _allUnknown);
        // The older nutrients keep their sum.
        expect(n.niacin100, closeTo(4, 1e-9));
      }
    });

    test('unknown is decided nutrient by nutrient', () {
      final n = compute([
        (_entity(), 100),
        (_entity({..._values, 'copper100': null}), 100),
      ]);

      expect(n.copper100, isNull);
      expect(n.thiamin100, closeTo(0.31, 1e-9));
    });

    test('an ingredient of 0 g does not count', () {
      expect(
        compute([(_entity(), 100), (_entity(const {}), 0)]).copper100,
        closeTo(0.37, 1e-9),
      );
      expect(
        _newerOf(compute([(_entity(const {}), 0)], weight: 100)),
        _allUnknown,
      );
    });

    test('an ingredient of unknown weight leaves the recipe unknown', () {
      RecipeIngredientEntity servings(MealNutrimentsEntity nutriments) =>
          RecipeIngredientEntity(
            snapshotMeal: _meal(nutriments),
            amount: 2,
            unit: 'serving',
            convertedAmountG: 0,
          );
      final known = RecipeIngredientEntity(
        snapshotMeal: _meal(_entity()),
        amount: 200,
        unit: 'g',
        convertedAmountG: 200,
      );

      for (final nutriments in [_entity(), _entity(const {})]) {
        final n = ComputeRecipeNutritionUseCase().compute([
          known,
          servings(nutriments),
        ]).perHundredG;
        expect(_newerOf(n), _allUnknown);
        expect(n.niacin100, closeTo(4, 1e-9));
      }
    });
  });

  group('backups', () {
    IntakeDBO viaJson(Map<String, dynamic> json) => IntakeDBO.fromJson(
      jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
    );
    MealNutrimentsEntity read(IntakeDBO intake) =>
        MealNutrimentsEntity.fromMealNutrimentsDBO(intake.meal.nutriments);

    test('JSON keeps all nine', () {
      expect(_newerOf(read(viaJson(_intake(_dbo()).toJson()))), _values);
    });

    test('JSON from an older version: unknown, the rest as it was', () {
      final json =
          jsonDecode(jsonEncode(_intake(_dbo()).toJson()))
              as Map<String, dynamic>;
      ((json['meal'] as Map)['nutriments'] as Map).removeWhere(
        (key, _) => _values.containsKey(key),
      );

      final n = read(viaJson(json));
      expect(_newerOf(n), _allUnknown);
      expect(n.niacin100, 4);
    });

    test('CSV keeps all nine, and unknown stays unknown', () {
      for (final (values, expected) in [
        (_values, _values),
        (const <String, dynamic>{}, _allUnknown),
      ]) {
        final csv = CsvDataExporter.intakesToCsv([_intake(_dbo(values))]);
        expect(
          _newerOf(read(CsvDataExporter.parseIntakesFromCsv(csv).single)),
          expected,
        );
      }
    });

    test('CSV from an older version, without the columns', () {
      final rows = [
        for (final line in CsvDataExporter.intakesToCsv([
          _intake(_dbo()),
        ]).trim().split('\n'))
          line.split(',')..length -= _values.length,
      ];
      expect(rows.first.last, 'meal_fixed_totals');

      final n = read(
        CsvDataExporter.parseIntakesFromCsv(
          rows.map((row) => row.join(',')).join('\n'),
        ).single,
      );
      expect(_newerOf(n), _allUnknown);
      expect(n.niacin100, 4);
    });

    test('CSV keeps them apart from the mark of a weightless Quick Add', () {
      final meal = _intake(_dbo()).meal;
      for (final fixed in [true, null]) {
        final back = CsvDataExporter.parseIntakesFromCsv(
          CsvDataExporter.intakesToCsv([
            _intake(_dbo())
              ..meal = MealDBO.fromJson(
                meal.toJson()
                  ..['nutriments'] = meal.nutriments.toJson()
                  ..['fixedTotals'] = fixed,
              ),
          ]),
        ).single;
        expect(back.meal.fixedTotals, fixed);
        expect(_newerOf(read(back)), _values);
      }
    });

    test('2.7.0 reads a CSV of this version and ignores the columns', () {
      final intake = ReleasedCsvReader.parseIntakesFromCsv(
        CsvDataExporter.intakesToCsv([_intake(_dbo())]),
      ).single;

      expect(intake.amount, 80);
      expect(read(intake).energyKcal100, 250);
      expect(read(intake).niacin100, 4);
      expect(_newerOf(read(intake)), _allUnknown);
    });
  });

  group('the database', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('newer_nutrients'));
    tearDown(() async {
      await Hive.close();
      Hive.resetAdapters();
      dir.deleteSync(recursive: true);
    });

    /// Stores [written] with one adapter and reads it with another one.
    Future<MealNutrimentsEntity> across(
      TypeAdapter<MealNutrimentsDBO> writer,
      TypeAdapter<MealNutrimentsDBO> reader,
      MealNutrimentsDBO written,
    ) async {
      Hive.init(dir.path);
      Hive.registerAdapter(writer);
      var box = await Hive.openBox<MealNutrimentsDBO>('n');
      await box.put('k', written);
      await box.close();
      Hive.resetAdapters();
      Hive.registerAdapter(reader);
      box = await Hive.openBox<MealNutrimentsDBO>('n');
      return MealNutrimentsEntity.fromMealNutrimentsDBO(box.get('k')!);
    }

    test('keeps all nine', () async {
      final n = await across(
        MealNutrimentsDBOAdapter(),
        MealNutrimentsDBOAdapter(),
        _dbo(),
      );
      expect(_newerOf(n), _values);
    });

    test('a food stored by 2.7.0: unknown, the rest as it was', () async {
      final n = await across(_Adapter270(), MealNutrimentsDBOAdapter(), _dbo());
      expect(_newerOf(n), _allUnknown);
      expect(n.energyKcal100, 250);
      expect(n.niacin100, 4);
    });

    test('2.7.0 can still read a food stored by this version', () async {
      final n = await across(MealNutrimentsDBOAdapter(), _Adapter270(), _dbo());
      expect(n.energyKcal100, 250);
      expect(n.niacin100, 4);
      expect(_newerOf(n), _allUnknown);
    });
  });

  group('sharing an Open Food Facts food', () {
    SharedMealPayload share(
      MealNutrimentsEntity logged,
      MealNutrimentsEntity product,
    ) => SharedMealPayload.fromIntakeList([
      IntakeEntity(
        id: 'i',
        unit: 'g',
        amount: 80,
        type: IntakeTypeEntity.breakfast,
        meal: _meal(logged),
        dateTime: DateTime(2026, 12, 30, 8),
      ),
    ], offProduct: (_) => MealDBO.fromMealEntity(_meal(product)));

    test('logged by an older version, product refreshed since: by barcode', () {
      final payload = share(_entity(const {}), _entity());
      expect(payload.offRefs, hasLength(1));
      expect(payload.items, isEmpty);
    });

    test('another value than the product has: with its values', () {
      final payload = share(_entity({..._values, 'copper100': 0.9}), _entity());
      expect(payload.offRefs, isEmpty);
      expect(payload.items, hasLength(1));
    });

    test('an older nutrient cleared by the user: with its values', () {
      final cleared = MealNutrimentsEntity.fromMealNutrimentsDBO(
        MealNutrimentsDBO.fromJson({..._macros, 'niacin100': null}),
      );
      expect(share(cleared, _entity()).offRefs, isEmpty);
    });
  });
}
