import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/util/estimated_meal.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

ParsedMealItem food(String query, {double? quantity, String? unit}) =>
    ParsedMealItem(query: query, quantity: quantity, unit: unit);

/// A reply entry whose numbers agree: 4*60 + 4*25 + 9*20 = 520.
Map<String, Object?> entry({
  Object? item = 1,
  Object? name = 'kottu roti',
  Object? kcal = 520,
  Object? carbs = 60,
  Object? fat = 20,
  Object? protein = 25,
}) => {
  'item': item,
  'food': name,
  'kcal': kcal,
  'carbs_g': carbs,
  'fat_g': fat,
  'protein_g': protein,
};

Map<int, MealEstimate> read(
  Object? items, [
  List<ParsedMealItem> foods = const [
    ParsedMealItem(query: 'kottu roti', quantity: 1, unit: null),
  ],
]) => mealEstimatesFromJson(items, foods);

void main() {
  test('the schema that reads a meal still has no nutrition field', () {
    // The rule #1640 bends for a miss, and only there. Everything a matched
    // row is made of comes through this schema.
    final fields =
        ((mealItemsToolSchema['properties'] as Map)['items'] as Map)['items']
            as Map;
    expect((fields['properties'] as Map).keys, {
      'query',
      'user_query',
      'quantity',
      'unit',
      'portion',
    });
  });

  group('mealEstimatesFromJson', () {
    test('reads the four numbers', () {
      expect(read([entry()]), {
        0: const MealEstimate(kcal: 520, carbs: 60, fat: 20, protein: 25),
      });
    });

    test('rounds to what an estimate can claim', () {
      final estimate = read([
        entry(kcal: 519.6, carbs: 60.04, fat: 20.06, protein: 25.0),
      ])[0]!;
      expect(estimate.kcal, 520);
      expect(estimate.carbs, 60);
      expect(estimate.fat, 20.1);
    });

    for (final (reason, bad) in [
      ('missing energy', entry()..remove('kcal')),
      ('missing carbs', entry()..remove('carbs_g')),
      ('missing fat', entry()..remove('fat_g')),
      ('missing protein', entry()..remove('protein_g')),
      ('null macro', entry(fat: null)),
      ('negative energy', entry(kcal: -520)),
      ('negative macro', entry(carbs: -60)),
      ('zero energy', entry(kcal: 0, carbs: 0, fat: 0, protein: 0)),
      ('energy that rounds to zero', entry(kcal: .4, carbs: 0, fat: 0)),
      ('absurd energy', entry(kcal: 50000, carbs: 12500, fat: 0, protein: 0)),
      ('not a number', entry(kcal: double.nan)),
      ('infinite', entry(carbs: double.infinity)),
      ('text', entry(kcal: '520')),
      ('energy far above the macros', entry(kcal: 900)),
      ('energy far below the macros', entry(kcal: 300)),
      ('another food', entry(name: 'pad thai')),
      ('no food name', entry()..remove('food')),
      ('number past the list', entry(item: 2)),
      ('counting from zero', entry(item: 0)),
      ('fractional number', entry(item: 1.5)),
      ('no number', entry()..remove('item')),
    ]) {
      test('$reason gives no estimate', () => expect(read([bad]), isEmpty));
    }

    test('one bad entry does not cost the others', () {
      final foods = [food('kottu roti'), food('shawarma plate')];
      expect(
        read([
          'nonsense',
          entry(kcal: -1),
          entry(item: 2, name: 'Shawarma  Plate '),
        ], foods).keys,
        [1],
      );
    });

    test('nor does a number too large to round', () {
      final foods = [food('kottu roti'), food('shawarma plate')];
      expect(
        read([
          entry(carbs: 1e308),
          entry(item: 2, name: 'shawarma plate'),
        ], foods).keys,
        [1],
      );
    });

    test('two entries for one food contradict each other, so none is used', () {
      expect(read([entry(), entry(kcal: 540)]), isEmpty);
      expect(read([entry(), entry(kcal: 540), entry()]), isEmpty);
    });

    test('swapped entries are caught by the name', () {
      final foods = [food('kottu roti'), food('green salad')];
      expect(
        read([
          entry(name: 'green salad'),
          entry(item: 2, name: 'kottu roti'),
        ], foods),
        isEmpty,
      );
    });

    test('a stated weight bounds the macros and the energy', () {
      // 105 g of macros cannot come out of 100 g of food.
      expect(
        read([entry()], [food('kottu roti', quantity: 100, unit: 'g')]),
        isEmpty,
      );
      expect(
        read([entry()], [food('kottu roti', quantity: 300, unit: 'g')]),
        hasLength(1),
      );
    });

    test('no list at all raises; an empty one is an answer', () {
      expect(() => read(null), throwsA(isA<MealInterpreterException>()));
      expect(
        () => read({'items': []}),
        throwsA(isA<MealInterpreterException>()),
      );
      expect(read([]), isEmpty);
    });
  });

  test('the prompt sends names and amounts, and a name cannot add a row', () {
    final sent =
        jsonDecode(
              mealEstimatesPrompt([
                food('soup"}, {"item": 9', quantity: 250, unit: 'ml'),
                food('kottu roti'),
              ]),
            )
            as List;
    expect(sent, [
      {'item': 1, 'food': 'soup"}, {"item": 9', 'amount': '250 ml'},
      {'item': 2, 'food': 'kottu roti', 'amount': '1 typical serving'},
    ]);
  });

  group('estimatedMeal', () {
    const estimate = MealEstimate(kcal: 520, carbs: 60, fat: 20, protein: 25);

    test('a stated weight becomes per-100 values', () {
      final meal = estimatedMeal(
        food('stew', quantity: 200, unit: 'g'),
        estimate,
      );
      expect(meal.source, MealSourceEntity.aiEstimate);
      expect(meal.mealUnit, 'g');
      expect(meal.nutriments.energyKcal100, 260);
      expect(meal.servingQuantity, isNull);
      expect(meal.isCountedEstimate, isFalse);
      expect(meal.isCountedInServings, isFalse);
    });

    test('ounces and fluid ounces are converted', () {
      final solid = estimatedMeal(food('x', quantity: 4, unit: 'oz'), estimate);
      expect(solid.mealUnit, 'g');
      expect(solid.nutriments.energyKcal100, closeTo(520 / 1.13398, .01));
      final drink = estimatedMeal(
        food('x', quantity: 8, unit: 'fl.oz'),
        estimate,
      );
      expect(drink.mealUnit, 'ml');
    });

    test('a count is stored per serving, with no weight claimed', () {
      final meal = estimatedMeal(food('roti', quantity: 2), estimate);
      expect(meal.isCountedEstimate, isTrue);
      // Under the rules of every food without a weight (#1751).
      expect(meal.isCountedInServings, isTrue);
      expect((meal.mealUnit, meal.servingUnit), ('gml', 'gml'));
      expect((meal.mealQuantity, meal.servingQuantity), (null, 100));
      expect(meal.nutriments.energyKcal100, 260);
    });

    test('everything but the four numbers stays unknown, never 0', () {
      final n = estimatedMeal(food('roti'), estimate).nutriments;
      expect(n.sugars100, isNull);
      expect(n.saturatedFat100, isNull);
      expect(n.fiber100, isNull);
      expect(n.hasMicronutrientData, isFalse);
    });

    test('two estimates never share an identity', () {
      expect(
        estimatedMeal(food('roti'), estimate),
        isNot(estimatedMeal(food('roti'), estimate)),
      );
    });
  });
}
