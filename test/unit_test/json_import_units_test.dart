import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/utils/json_meal_importer.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_meal_payload.dart';
import 'package:opennutritracker/features/meal_detail/util/meal_quantity_converter.dart';

/// One pasted entry of 400 kcal, 20 g carbs, 10 g fat and 40 g protein.
IntakeEntity _import({
  Object? amount = 4,
  Object? unit = 'oz',
  Object? servingSize,
}) {
  final result = JsonMealImporter.parse(
    jsonEncode({
      'name': 'Steak',
      'kcal': 400,
      'protein': 40,
      'carbs': 20,
      'fat': 10,
      'amount': ?amount,
      'unit': ?unit,
      'serving_size': ?servingSize,
    }),
    now: DateTime(2026, 5, 13),
  );
  expect(result.errors, isEmpty);
  return result.intakes.single;
}

void _expectTotals(IntakeEntity intake) {
  expect(intake.totalKcal, closeTo(400, 1e-9));
  expect(intake.totalProteinsGram, closeTo(40, 1e-9));
  expect(intake.totalCarbsGram, closeTo(20, 1e-9));
  expect(intake.totalFatsGram, closeTo(10, 1e-9));
}

void main() {
  group('a food pasted in a weight or volume unit', () {
    test('4 oz logged again as 4 oz has the pasted energy', () {
      final meal = _import().meal;

      expect(kcalForQuantity(4, 'oz', meal), closeTo(400, 1e-9));
      expect(kcalForQuantity(113.398, 'g', meal), closeTo(400, 1e-9));
    });

    for (final (unit, base, one) in [
      ('kg', 'g', 1000.0),
      ('mg', 'g', 0.001),
      ('oz', 'g', 28.3495),
      ('lb', 'g', 453.592),
      ('l', 'ml', 1000.0),
      ('dl', 'ml', 100.0),
      ('cl', 'ml', 10.0),
      ('fl oz', 'ml', 29.5735),
    ]) {
      test('$unit is stored in $base with the totals unchanged', () {
        final intake = _import(unit: unit);

        expect(intake.unit, base);
        expect(intake.meal.mealUnit, base);
        expect(intake.meal.servingUnit, base);
        expect(intake.amount, closeTo(4 * one, 1e-9));
        expect(double.parse(intake.meal.mealQuantity!), closeTo(4 * one, 1e-3));
        _expectTotals(intake);
      });
    }

    for (final (spelling, unit) in [
      ('OZ', 'oz'),
      ('oz.', 'oz'),
      ('ounces', 'oz'),
      ('lbs', 'lb'),
      ('Pounds', 'lb'),
      ('Kilograms', 'kg'),
      ('milligram', 'mg'),
      ('L', 'l'),
      ('litres', 'l'),
      ('liter', 'l'),
      ('dL', 'dl'),
      ('centilitre', 'cl'),
      ('fl.oz', 'fl oz'),
      ('fl. oz.', 'fl oz'),
      ('floz', 'fl oz'),
      ('Fluid Ounces', 'fl oz'),
    ]) {
      test('"$spelling" is read as $unit', () {
        final spelled = _import(unit: spelling);
        final plain = _import(unit: unit);

        expect(spelled.unit, plain.unit);
        expect(spelled.amount, plain.amount);
        expect(spelled.meal.servingSize, plain.meal.servingSize);
      });
    }

    for (final (spelling, base) in [
      ('G', 'g'),
      ('grams', 'g'),
      ('mL', 'ml'),
      ('millilitres', 'ml'),
      ('gr', 'g'),
      ('Gramm', 'g'),
      ('gramos', 'g'),
      ('г', 'g'),
      ('克', 'g'),
      ('cc', 'ml'),
      ('мл', 'ml'),
    ]) {
      test('"$spelling" is $base', () {
        final intake = _import(amount: 50, unit: spelling);

        expect(intake.unit, base);
        expect(intake.meal.mealUnit, base);
        expect(intake.amount, 50);
        _expectTotals(intake);
      });
    }

    test('without serving_size one serving is the pasted amount', () {
      final meal = _import().meal;

      expect(kcalForQuantity(1, 'serving', meal), closeTo(400, 1e-9));
      expect(meal.servingSize, '113.398 g');
    });

    test('serving_size is in the pasted unit too', () {
      final meal = _import(servingSize: 2).meal;

      expect(meal.servingQuantity, closeTo(56.699, 1e-9));
      expect(meal.servingSize, '56.699 g');
      expect(kcalForQuantity(1, 'serving', meal), closeTo(200, 1e-9));
    });

    test('an amount that does not convert evenly has a short label', () {
      final intake = _import(amount: 3);

      expect(intake.meal.servingSize, '85.0485 g');
      expect(intake.meal.mealQuantity, '85.0485');
      _expectTotals(intake);
    });
  });

  group('a food pasted in a unit without a weight', () {
    for (final unit in ['piece', 'slice', 'serving', 'cup', 'xyz']) {
      test('"$unit" is counted in servings', () {
        final intake = _import(amount: 2, unit: unit);

        expect(intake.meal.isCountedInServings, isTrue);
        expect(intake.unit, 'serving');
        expect(intake.amount, 2 * MealEntity.countedServing);
        _expectTotals(intake);
        expect(kcalForQuantity(1, 'serving', intake.meal), closeTo(200, 1e-9));
        expect(kcalForQuantity(2, 'serving', intake.meal), closeTo(400, 1e-9));
      });
    }

    test('serving_size says how many make one serving', () {
      final intake = _import(amount: 4, unit: 'slice', servingSize: 2);

      expect(intake.meal.isCountedInServings, isTrue);
      expect(intake.amount, 2 * MealEntity.countedServing);
      _expectTotals(intake);
      expect(kcalForQuantity(1, 'serving', intake.meal), closeTo(200, 1e-9));
    });
  });

  group('what the import already stored in the app\'s units', () {
    for (final unit in ['g', 'ml', 'g/ml', 'gml']) {
      test('$unit stays as pasted', () {
        final intake = _import(amount: 50, unit: unit);

        expect(intake.unit, unit);
        expect(intake.amount, 50);
        expect(intake.meal.mealUnit, unit);
        expect(intake.meal.mealQuantity, '50.0');
        expect(intake.meal.servingQuantity, isNull);
        expect(intake.meal.servingSize, '50.0 $unit');
        expect(intake.meal.isCountedInServings, isFalse);
        _expectTotals(intake);
      });
    }

    test('a missing or blank unit is g', () {
      expect(_import(unit: null).unit, 'g');
      expect(_import(unit: '  ').unit, 'g');
      expect(_import(unit: null).amount, 4);
    });
  });

  test('an amount or serving_size of 0 is refused in any unit', () {
    for (final unit in ['oz', 'piece']) {
      for (final sizes in ['"amount":0', '"amount":4,"serving_size":0']) {
        final result = JsonMealImporter.parse(
          '{"name":"Steak","kcal":400,"protein":40,"carbs":20,"fat":10,'
          '"unit":"$unit",$sizes}',
        );

        expect(result.intakes, isEmpty, reason: '$unit $sizes');
        expect(result.errors.single, contains('must be a positive number'));
      }
    }
  });

  group('sharing the imported entry by QR code', () {
    SharedMealItem received(IntakeEntity intake) =>
        SharedMealPayload.fromJsonString(
          SharedMealPayload.fromIntakeList([intake]).toJsonString(),
        ).items.single;

    test('4 oz arrives as 113.4 g with its energy', () {
      final item = received(_import());
      final meal = item.toMealEntity();

      expect(item.amount, 113.4);
      expect(meal.mealUnit, 'g');
      // One decimal per value in the code.
      expect(item.amount * meal.nutriments.energyPerUnit!, closeTo(400, 0.1));
      expect(kcalForQuantity(4, 'oz', meal), closeTo(400, 0.1));
    });

    test('2 pieces arrive as 2 servings', () {
      final item = received(_import(amount: 2, unit: 'piece'));
      final meal = item.toMealEntity();

      expect(meal.isCountedInServings, isTrue);
      expect(item.amount, 200);
      expect(kcalForQuantity(2, 'serving', meal), closeTo(400, 1e-9));
    });
  });
}
