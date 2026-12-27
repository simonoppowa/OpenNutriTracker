import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/util/estimated_meal.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_meal_payload.dart';

import '../helpers/hive_test_setup.dart';

/// The mark has to outlive every place an entry can go (#1640).

const _estimate = MealEstimate(kcal: 520, carbs: 60, fat: 20, protein: 25);

/// Two servings of a food nobody weighed.
IntakeEntity _counted() => IntakeEntity(
  id: 'counted',
  unit: 'serving',
  amount: 200,
  type: IntakeTypeEntity.dinner,
  meal: estimatedMeal(
    const ParsedMealItem(query: 'kottu roti', quantity: 2, unit: null),
    _estimate,
  ),
  dateTime: DateTime(2026, 1, 1),
);

IntakeEntity _weighed() => IntakeEntity(
  id: 'weighed',
  unit: 'g',
  amount: 300,
  type: IntakeTypeEntity.dinner,
  meal: estimatedMeal(
    const ParsedMealItem(query: 'stew', quantity: 300, unit: 'g'),
    _estimate,
  ),
  dateTime: DateTime(2026, 1, 1),
);

/// [read] is [original] as far as the user can tell.
void _expectSame(IntakeEntity read, IntakeEntity original) {
  expect(read.meal.source, MealSourceEntity.aiEstimate);
  expect(read.meal.name, original.meal.name);
  expect(read.meal.isCountedEstimate, original.meal.isCountedEstimate);
  expect(read.meal.isCountedInServings, original.meal.isCountedInServings);
  expect(read.amount, original.amount);
  expect(read.totalKcal, closeTo(520, .5));
  // Unknown stays unknown.
  expect(read.meal.nutriments.sugars100, isNull);
  expect(read.meal.nutriments.fiber100, isNull);
  expect(read.meal.nutriments.hasMicronutrientData, isFalse);
}

void main() {
  for (final original in [_counted(), _weighed()]) {
    group('a ${original.id} estimate keeps its mark', () {
      final dbo = IntakeDBO.fromIntakeEntity(original);

      test('in the database', () async {
        registerHiveAdaptersOnce();
        final dir = await Directory.systemTemp.createTemp('ai_estimate');
        addTearDown(() async {
          await Hive.close();
          await dir.delete(recursive: true);
        });
        Hive.init(dir.path);
        final box = await Hive.openBox<IntakeDBO>('intakes');
        await box.put('a', dbo);
        await box.close();
        final read = (await Hive.openBox<IntakeDBO>('intakes')).get('a')!;
        _expectSame(IntakeEntity.fromIntakeDBO(read), original);
      });

      test('in a JSON backup', () {
        final json = jsonDecode(jsonEncode(dbo.toJson()));
        _expectSame(
          IntakeEntity.fromIntakeDBO(IntakeDBO.fromJson(json)),
          original,
        );
      });

      test('in a CSV export', () {
        final csv = CsvDataExporter.intakesToCsv([dbo]);
        expect(csv, contains('aiEstimate'));
        final read = CsvDataExporter.parseIntakesFromCsv(csv).single;
        _expectSame(IntakeEntity.fromIntakeDBO(read), original);
      });

      test('in a shared code', () {
        final code = SharedMealPayload.fromIntakeList([original]);
        final item = SharedMealPayload.fromJsonString(
          code.toJsonString(),
        ).items.single;
        _expectSame(
          IntakeEntity(
            id: 'imported',
            unit: item.unit,
            amount: item.amount,
            type: IntakeTypeEntity.dinner,
            meal: item.toMealEntity(),
            dateTime: DateTime(2026, 1, 1),
          ),
          original,
        );
      });
    });
  }

  test('a weighed estimate with a serving size is shared by weight', () {
    final weighed = _weighed();
    final meal = weighed.meal;
    final item = SharedMealItem.fromIntakeEntity(
      IntakeEntity(
        id: 'sized',
        unit: 'serving',
        amount: 250,
        type: IntakeTypeEntity.dinner,
        meal: MealEntity(
          code: meal.code,
          name: meal.name,
          url: null,
          mealQuantity: null,
          mealUnit: 'g',
          servingQuantity: 250,
          servingUnit: 'g',
          servingSize: null,
          nutriments: meal.nutriments,
          source: meal.source,
        ),
        dateTime: DateTime(2026, 1, 1),
      ),
    );
    // As "serving" the receiver would read it as 2.5 of the counted kind.
    expect((item.amount, item.unit), (250, 'g'));
    expect(item.toMealEntity().isCountedEstimate, isFalse);
    expect(item.toMealEntity().isAiEstimate, isTrue);
  });

  group('a backup and older apps', () {
    Map<String, dynamic> exported() =>
        jsonDecode(jsonEncode(MealDBO.fromMealEntity(_counted().meal)))
            as Map<String, dynamic>;

    test('an older app finds a source it knows', () {
      // It throws on any other name, and one throw refuses the whole backup.
      const known = {'unknown', 'custom', 'off', 'fdc', 'recipe'};
      expect(known, contains(exported()['source']));
      expect(exported()['aiEstimate'], isTrue);
    });

    test('a backup from before estimates reads as it did', () {
      final json = exported()..remove('aiEstimate');
      expect(MealDBO.fromJson(json).source, MealSourceDBO.unknown);
      expect(
        MealDBO.fromJson({...json, 'source': 'off'}).source,
        MealSourceDBO.off,
      );
    });

    test('only true marks an estimate', () {
      for (final value in [false, null, 'true', 1]) {
        expect(
          MealDBO.fromJson({...exported(), 'aiEstimate': value}).source,
          MealSourceDBO.unknown,
        );
      }
    });

    test('no other food is given the key', () {
      final json = MealDBO.fromMealEntity(MealEntity.empty()).toJson();
      expect(json, isNot(contains('aiEstimate')));
    });
  });
}
