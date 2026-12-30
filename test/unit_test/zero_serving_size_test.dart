import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_product_dto.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/bulk_add_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/meal_detail/util/last_portion.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_quantity_dialog.dart';
import 'package:opennutritracker/features/recipes/util/recipe_ingredient_from_intake.dart';
import 'package:opennutritracker/generated/l10n.dart';

import 'bulk_add_bloc_test.dart' show blocWith;

/// What Open Food Facts returned for 3038359005572 on 2026-12-29, with the
/// serving left to the test: it has 0 there, as a number and as text.
Map<String, dynamic> _pesto(Object? quantity, String? size) => {
  'code': '3038359005572',
  'product_name': 'Pesto',
  'quantity': '200 g',
  'product_quantity': 200,
  'serving_quantity': quantity,
  'serving_quantity_unit': 'g',
  'serving_size': size,
  'nutriments': {
    'energy-kcal_100g': 281,
    'carbohydrates_100g': 8,
    'fat_100g': 25,
    'proteins_100g': 5,
  },
};

MealEntity _product(Object? quantity, String? size) =>
    MealEntity.fromOFFProduct(
      OFFProductDTO.fromJson(_pesto(quantity, size)),
      detailed: true,
    );

/// A row as an earlier version stored it, zero serving included.
MealDBO _stored(
  double? quantity,
  String? size, {
  String unit = 'g',
  String? package,
}) {
  final row = MealDBO.fromMealEntity(_product(null, null));
  return MealDBO(
    code: row.code,
    name: row.name,
    brands: row.brands,
    thumbnailImageUrl: row.thumbnailImageUrl,
    mainImageUrl: row.mainImageUrl,
    url: row.url,
    mealQuantity: package ?? row.mealQuantity,
    mealUnit: unit,
    servingQuantity: quantity,
    servingUnit: unit,
    servingSize: size,
    nutriments: MealNutrimentsDBO.fromProductNutrimentsEntity(
      _product(null, null).nutriments,
    ),
    source: row.source,
    detailed: true,
  );
}

/// The one row Describe makes of [text] when the search finds [meal].
Future<BulkAddRow> _describe(
  String text,
  MealEntity meal, {
  bool imperial = false,
}) async {
  final bloc = blocWith({
    'pesto': [meal],
  });
  addTearDown(bloc.close);
  bloc.add(ParseBulkTextEvent(text: text, usesImperialUnits: imperial));
  final loaded = await bloc.stream.firstWhere((s) => s is BulkAddLoadedState);
  return (loaded as BulkAddLoadedState).rows.single;
}

(String, String) _shown(BulkAddRow row) => (row.amountText, row.effectiveUnit);

Future<LogTrayItem> _quickAdd(
  WidgetTester tester,
  MealEntity meal, {
  bool imperial = false,
}) async {
  LogTrayItem? item;
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.supportedLocales,
      home: Builder(
        builder: (context) {
          item = defaultLogTrayItem(
            context,
            meal,
            usesImperialUnits: imperial,
            defaultToRawFoodUnits: false,
          );
          return const SizedBox();
        },
      ),
    ),
  );
  return item!;
}

void main() {
  // A serving that weighs nothing is no serving: the product is logged by
  // weight, as one without a serving size. "1 serving" of it was 0 g, 0 kcal.
  final useless = <(String, Object?, String?)>[
    ('0, as number and as text', 0, '0 g'),
    ('0 as a number', 0, null),
    ('0 as a string', '0', null),
    ('0 as text only', null, '0 g'),
    ('0.0 ml as text only', null, '0,0 ml'),
    ('negative', -30, null),
    ('NaN', 'NaN', null),
    ('infinite', 'Infinity', null),
    ('missing', null, null),
  ];

  for (final (what, quantity, size) in useless) {
    group('a serving that is $what', () {
      test('is no serving', () {
        final meal = _product(quantity, size);
        expect(meal.servingQuantity, isNull);
        expect(meal.scalableServingQuantity, isNull);
        expect(meal.hasServingValues, isFalse);
      });

      testWidgets('+ adds 100 g', (tester) async {
        final item = await _quickAdd(tester, _product(quantity, size));
        expect((item.quantity, item.unit, item.amount), (100, 'g', 100));
      });

      testWidgets('+ adds 1 oz in imperial', (tester) async {
        final item = await _quickAdd(
          tester,
          _product(quantity, size),
          imperial: true,
        );
        expect((item.quantity, item.unit), (1, 'oz'));
        expect(item.amount, closeTo(28.35, 0.01));
      });

      test('Describe starts at 100 g/ml', () async {
        final row = await _describe('pesto', _product(quantity, size));
        expect(_shown(row), ('100', 'g/ml'));
        expect(row.allowedUnits, isNot(contains('serving')));
        expect(row.willBeLogged, isTrue);
      });

      test('Describe starts at 1 oz in imperial', () async {
        final row = await _describe(
          'pesto',
          _product(quantity, size),
          imperial: true,
        );
        expect(_shown(row), ('1', 'oz'));
      });

      test('Describe holds back a count it cannot weigh', () async {
        final row = await _describe('2 pesto', _product(quantity, size));
        expect(row.effectiveUnit, 'g/ml');
        expect(row.amountNeedsCheck, isTrue);
        expect(row.willBeLogged, isFalse);
      });
    });
  }

  group('a real serving still counts', () {
    for (final (what, quantity, size, grams) in [
      ('as a number', 30, null, 30.0),
      ('as text only', null, '1 jar (45 g)', 45.0),
      // The text has the weight the number lacks.
      ('as text beside a number of 0', 0, '30 g', 30.0),
      ('below 1 g', 0.3, null, 0.3),
    ]) {
      testWidgets(what, (tester) async {
        final meal = _product(quantity, size);
        expect(meal.hasServingValues, isTrue);
        expect(meal.scalableServingQuantity, grams);
        final item = await _quickAdd(tester, meal);
        expect((item.quantity, item.unit, item.amount), (1, 'serving', grams));
      });
    }

    test('in Describe', () async {
      final row = await _describe('2 pesto', _product(30, '30 g'));
      expect(_shown(row), ('2', 'serving'));
      expect(row.willBeLogged, isTrue);
    });

    test('a text without a weight is still a serving text', () {
      expect(_product(0, '1 jar').hasServingValues, isTrue);
      expect(_product(0, '1 jar').scalableServingQuantity, isNull);
    });
  });

  group('a product stored with a useless serving', () {
    for (final quantity in [0.0, -1.0, double.nan, double.infinity]) {
      testWidgets('$quantity is read as one without', (tester) async {
        final meal = MealEntity.fromMealDBO(_stored(quantity, '0 g'));
        expect(meal.servingQuantity, isNull);
        expect(meal.hasServingValues, isFalse);
        expect((await _quickAdd(tester, meal)).amount, 100);
        expect(_shown(await _describe('pesto', meal)), ('100', 'g/ml'));
        // And is not written back.
        expect(MealDBO.fromMealEntity(meal).servingQuantity, isNull);
      });
    }

    testWidgets('a drink opens on 1 fl oz in imperial', (tester) async {
      // A bottle too large to be one portion; a small one opens on the whole
      // package (#1755).
      final meal = MealEntity.fromMealDBO(
        _stored(0, '0 ml', unit: 'ml', package: '1000'),
      );
      final item = await _quickAdd(tester, meal, imperial: true);
      expect((item.quantity, item.unit), (1, 'fl.oz'));
      expect(item.amount, closeTo(29.57, 0.01));
    });
  });

  group('an entry logged as 1 serving of 0 g', () {
    final intake = IntakeEntity(
      id: 'old',
      unit: 'serving',
      amount: 0,
      type: IntakeTypeEntity.lunch,
      meal: MealEntity.fromMealDBO(_stored(0, '0 g')),
      dateTime: DateTime(2026, 12, 1),
    );

    test('stays as it was logged', () {
      expect(intake.amount, 0);
      expect(intake.totalKcal, 0);
    });

    test('is not what the product opens on again', () {
      expect(lastPortionFor(intake.meal, intake), isNull);
    });

    test('becomes a recipe ingredient in grams', () {
      final ingredient = recipeIngredientFromIntake(intake);
      expect((ingredient.amount, ingredient.unit), (0, 'g'));
    });
  });

  test('a CSV backup of it comes back as a food without a serving', () {
    final csv = CsvDataExporter.intakesToCsv([
      IntakeDBO(
        id: 'old',
        unit: 'serving',
        amount: 0,
        type: IntakeTypeDBO.lunch,
        meal: _stored(0, '0 g'),
        dateTime: DateTime(2026, 12, 1),
      ),
    ]);
    final restored = IntakeEntity.fromIntakeDBO(
      CsvDataExporter.parseIntakesFromCsv(csv).single,
    );
    expect((restored.amount, restored.unit), (0, 'serving'));
    expect(restored.meal.hasServingValues, isFalse);
  });

  testWidgets('a recipe ingredient of it is asked for in grams', (
    tester,
  ) async {
    IngredientQuantitySelection? picked;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  picked = await showIngredientQuantityDialog(
                    context,
                    meal: _product(0, '0 g'),
                  ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '40');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect((picked!.amount, picked!.unit), (40, 'g'));
  });

  test('a custom food typed with a serving of 0 has none', () {
    final meal = MealEntity(
      code: 'own',
      name: 'Own food',
      url: null,
      mealQuantity: '100',
      mealUnit: 'g',
      servingQuantity: 0,
      servingUnit: 'g',
      servingSize: null,
      nutriments: MealNutrimentsEntity.empty(),
      source: MealSourceEntity.custom,
    );
    expect(meal.servingQuantity, isNull);
    expect(meal.hasServingValues, isFalse);
  });
}
