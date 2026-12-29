import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/json_meal_importer.dart';

void main() {
  group('JsonMealImporter.parse', () {
    final fixedNow = DateTime(2026, 5, 13);

    test('parses a single valid object and writes one intake', () {
      const json = '{"name":"Apple","kcal":95,"protein":0.5,"carbs":25,'
          '"fat":0.3,"mealType":"snack","amount":100,"unit":"g",'
          '"date":"2026-05-13"}';

      final result = JsonMealImporter.parse(json, now: fixedNow);

      expect(result.errors, isEmpty);
      expect(result.intakes, hasLength(1));
      final intake = result.intakes.single;
      expect(intake.meal.name, 'Apple');
      expect(intake.amount, 100);
      expect(intake.unit, 'g');
      expect(intake.type, IntakeTypeEntity.snack);
      expect(intake.dateTime, DateTime(2026, 5, 13));
      // Back-projection: 95 kcal in 100 g = 95 per 100 g.
      expect(intake.meal.nutriments.energyKcal100, closeTo(95, 0.001));
      expect(intake.totalKcal, closeTo(95, 0.001));
      expect(intake.totalCarbsGram, closeTo(25, 0.001));
      expect(intake.totalFatsGram, closeTo(0.3, 0.001));
      expect(intake.totalProteinsGram, closeTo(0.5, 0.001));
    });

    test('parses an array of three entries', () {
      const json = '['
          '{"name":"Oats","kcal":150,"protein":5,"carbs":27,"fat":2.5,'
          '"mealType":"breakfast","amount":40,"unit":"g"},'
          '{"name":"Banana","kcal":105,"protein":1.3,"carbs":27,"fat":0.4,'
          '"mealType":"snack","amount":120,"unit":"g"},'
          '{"name":"Chicken","kcal":165,"protein":31,"carbs":0,"fat":3.6,'
          '"mealType":"dinner","amount":100,"unit":"g"}'
          ']';

      final result = JsonMealImporter.parse(json, now: fixedNow);

      expect(result.errors, isEmpty);
      expect(result.intakes, hasLength(3));
      expect(result.intakes[0].meal.name, 'Oats');
      expect(result.intakes[0].type, IntakeTypeEntity.breakfast);
      expect(result.intakes[1].meal.name, 'Banana');
      expect(result.intakes[1].type, IntakeTypeEntity.snack);
      expect(result.intakes[2].meal.name, 'Chicken');
      expect(result.intakes[2].type, IntakeTypeEntity.dinner);
    });

    test('malformed JSON surfaces a parse error and no intakes', () {
      const json = '{"name":"Apple", "kcal":';

      final result = JsonMealImporter.parse(json, now: fixedNow);

      expect(result.intakes, isEmpty);
      expect(result.errors, hasLength(1));
      expect(result.errors.single, startsWith('Could not parse:'));
    });

    test('missing required field surfaces a per-entry error', () {
      // No "name" key.
      const json = '{"kcal":95,"protein":0.5,"carbs":25,"fat":0.3}';

      final result = JsonMealImporter.parse(json, now: fixedNow);

      expect(result.intakes, isEmpty);
      expect(result.errors, hasLength(1));
      expect(result.errors.single, contains('missing required field'));
      expect(result.errors.single, contains('name'));
    });

    test('defaults: mealType snack, amount 100, unit g, date today', () {
      const json = '{"name":"Apple","kcal":52,"protein":0.3,"carbs":14,"fat":0.2}';

      final result = JsonMealImporter.parse(json, now: fixedNow);

      expect(result.errors, isEmpty);
      final intake = result.intakes.single;
      expect(intake.type, IntakeTypeEntity.snack);
      expect(intake.amount, 100);
      expect(intake.unit, 'g');
      expect(intake.dateTime, DateTime(2026, 5, 13));
    });

    test('rejects an unknown mealType with a clear message', () {
      const json =
          '{"name":"Apple","kcal":52,"protein":0.3,"carbs":14,"fat":0.2,'
          '"mealType":"brunch"}';

      final result = JsonMealImporter.parse(json, now: fixedNow);

      expect(result.intakes, isEmpty);
      expect(result.errors.single, contains('mealType'));
      expect(result.errors.single, contains('brunch'));
    });

    test('rejects a non-positive amount', () {
      const json = '{"name":"Apple","kcal":52,"protein":0.3,"carbs":14,'
          '"fat":0.2,"amount":0}';

      final result = JsonMealImporter.parse(json, now: fixedNow);

      expect(result.intakes, isEmpty);
      expect(result.errors.single, contains('amount'));
    });

    test('rejects a malformed date string', () {
      const json = '{"name":"Apple","kcal":52,"protein":0.3,"carbs":14,'
          '"fat":0.2,"date":"yesterday"}';

      final result = JsonMealImporter.parse(json, now: fixedNow);

      expect(result.intakes, isEmpty);
      expect(result.errors.single, contains('date'));
    });

    test('empty input is reported, not silently treated as zero entries', () {
      final result = JsonMealImporter.parse('   ', now: fixedNow);

      expect(result.intakes, isEmpty);
      expect(result.errors, hasLength(1));
      expect(result.errors.single, contains('empty'));
    });

    test('top-level non-object, non-array JSON is reported', () {
      final result = JsonMealImporter.parse('42', now: fixedNow);

      expect(result.intakes, isEmpty);
      expect(result.errors.single, contains('object or an array'));
    });

    test('amount > 100 back-projects nutriments to per-100[unit]', () {
      // 200 kcal at 200 g amount = 100 kcal / 100 g, doubled to land
      // back at 200 kcal for the logged entry.
      const json = '{"name":"Yoghurt","kcal":200,"protein":10,"carbs":20,'
          '"fat":8,"amount":200,"unit":"g"}';

      final result = JsonMealImporter.parse(json, now: fixedNow);

      expect(result.errors, isEmpty);
      final intake = result.intakes.single;
      expect(intake.meal.nutriments.energyKcal100, closeTo(100, 0.001));
      expect(intake.totalKcal, closeTo(200, 0.001));
      expect(intake.totalProteinsGram, closeTo(10, 0.001));
    });

    test('serving_size populates servingQuantity on the saved meal', () {
      // Issue #420 / #421: a saved custom meal with serving values set
      // makes meal-detail default re-logged quantities to 1 serving.
      const json = '{"name":"Banana","kcal":89,"protein":1.1,"carbs":22.8,'
          '"fat":0.3,"amount":100,"unit":"g","serving_size":118}';

      final result = JsonMealImporter.parse(json, now: fixedNow);

      expect(result.errors, isEmpty);
      final meal = result.intakes.single.meal;
      expect(meal.servingQuantity, 118);
      expect(meal.servingSize, '118 g');
      expect(meal.hasServingValues, isTrue);
    });

    test('serving_size omitted leaves servingQuantity null', () {
      const json = '{"name":"Apple","kcal":52,"protein":0.3,"carbs":14,'
          '"fat":0.2}';

      final result = JsonMealImporter.parse(json, now: fixedNow);

      expect(result.errors, isEmpty);
      expect(result.intakes.single.meal.servingQuantity, isNull);
    });

    test('non-positive serving_size is rejected', () {
      const json = '{"name":"Apple","kcal":52,"protein":0.3,"carbs":14,'
          '"fat":0.2,"serving_size":0}';

      final result = JsonMealImporter.parse(json, now: fixedNow);

      expect(result.intakes, isEmpty);
      expect(result.errors.single, contains('serving_size'));
    });

    test('decimal serving_size like 62.5 is preserved', () {
      const json = '{"name":"Protein Bar","kcal":400,"protein":20,"carbs":35,'
          '"fat":15,"serving_size":62.5}';

      final result = JsonMealImporter.parse(json, now: fixedNow);

      expect(result.errors, isEmpty);
      final meal = result.intakes.single.meal;
      expect(meal.servingQuantity, 62.5);
      expect(meal.servingSize, '62.5 g');
    });
  });

  group('JsonMealImporter.parse refuses values that are not real', () {
    // The second entry is fine, so each case also shows that only the bad one
    // is left out.
    JsonImportResult parseWith(String fields) => JsonMealImporter.parse(
          '[{"name":"Bad","kcal":95,"protein":0.5,"carbs":25,"fat":0.3,$fields},'
          '{"name":"Good","kcal":95,"protein":0.5,"carbs":25,"fat":0.3}]',
          now: DateTime(2026, 5, 13),
        );

    void expectRefused(String fields, String message) {
      final result = parseWith(fields);
      expect(result.intakes.map((i) => i.meal.name), ['Good'], reason: fields);
      expect(result.errors, [startsWith('Entry 1: $message')], reason: fields);
    }

    // A later key replaces an earlier one, so these override the valid values.
    for (final value in ['"NaN"', '"Infinity"', '"-Infinity"', '"1e400"', '1e400', '-1e400']) {
      test('$value as a number', () {
        for (final key in ['kcal', 'protein', 'carbs', 'fat']) {
          expectRefused('"$key":$value', 'kcal / protein / carbs / fat must all be numbers');
        }
        expectRefused('"amount":$value', 'amount must be a positive number');
        expectRefused('"serving_size":$value', 'serving_size must be a positive number');
      });
    }

    test('a negative amount or serving_size', () {
      expectRefused('"amount":-5', 'amount must be a positive number');
      expectRefused('"serving_size":-5', 'serving_size must be a positive number');
    });

    test('numbers that only overflow once converted', () {
      const message = 'the numbers are too large or too small';
      // Per 100 g this is more than a double holds.
      expectRefused('"kcal":1e300,"amount":1e-10', message);
      expectRefused('"kcal":0,"protein":0,"carbs":0,"fat":0,"amount":1e-320', message);
      // The import turns kg into g, and a piece into a serving.
      expectRefused('"amount":1e307,"unit":"kg"', message);
      expectRefused('"amount":1e-323,"unit":"mg"', message);
      expectRefused('"serving_size":1e307,"unit":"kg"', message);
      expectRefused('"serving_size":1e-320,"unit":"piece"', message);
    });

    for (final date in [
      '2026-02-30',
      '2026-02-29',
      '2100-02-29',
      '2026-04-31',
      '2026-13-01',
      '2026-00-10',
      '2026-01-00',
      '20260230',
      '2026-02-30T12:00:00',
      '2026-02-30T12:00:00Z',
      '2026-02-30T12:00:00+02:00',
      '2026-05-13T25:00',
      '2026-05-13T24:30',
      '2026-05-13T12:60',
      '2026-05-13T12:00:60',
      '2026-05-13T12:00+24:00',
      '2026-05-13T12:00+02:60',
      '999999-01-01',
    ]) {
      test('$date as a date', () {
        expectRefused(
          '"date":"$date"',
          'date must be ISO-8601 (for example "2026-05-13"); got "$date"',
        );
      });
    }

    test('dates that exist import as before', () {
      for (final date in [
        '2026-05-13',
        '20260513',
        '2028-02-29',
        '2000-02-29',
        '2026-12-31',
        '2026-05-13T23:59:59.999',
        '2026-05-13 08:15',
        '2026-05-13T24:00',
        '2026-05-13T00:00:00Z',
        '2026-05-13T20:00-05:00',
        '2026-05-13T20:00+05:45',
      ]) {
        final result = parseWith('"date":"$date"');
        expect(result.errors, isEmpty, reason: date);
        expect(result.intakes, hasLength(2), reason: date);
        if (date.contains('+') || date.endsWith('-05:00')) continue;
        expect(
          result.intakes.first.dateTime.isAtSameMomentAs(DateTime.parse(date)),
          isTrue,
          reason: date,
        );
      }
    });

    // Some zones skip midnight, or an hour of the night, when the clocks go
    // forward. Those days are real, whatever zone this runs in; `just
    // test_dst` runs it in one that skips midnight (TZ=Africa/Cairo).
    test('every day and hour of the year is accepted', () {
      for (var i = 0; i < 365; i++) {
        final day = DateTime.utc(2026, 1, 1 + i).toIso8601String().substring(0, 10);
        for (final date in [day, '${day}T00:00', '${day}T02:30']) {
          expect(parseWith('"date":"$date"').errors, isEmpty, reason: date);
        }
      }
    });

    test('large and negative numbers that are finite import as before', () {
      final large = parseWith('"kcal":1e6,"amount":1e6');
      expect(large.errors, isEmpty);
      expect(large.intakes.first.totalKcal, closeTo(1e6, 0.001));
      final negative = parseWith('"kcal":-50');
      expect(negative.errors, isEmpty);
      expect(negative.intakes.first.totalKcal, closeTo(-50, 0.001));
    });
  });

  group('JsonMealImporter.sampleJson', () {
    test('parses cleanly with no errors and produces real intakes', () {
      final result = JsonMealImporter.parse(
        JsonMealImporter.sampleJson(),
        now: DateTime(2026, 5, 13),
      );
      expect(result.errors, isEmpty,
          reason: 'the bundled sample must always be parseable');
      expect(result.intakes, isNotEmpty);
      // Each entry's stored MealEntity should at least have a name.
      for (final intake in result.intakes) {
        expect(intake.meal.name, isNotNull);
        expect(intake.meal.name, isNotEmpty);
      }
    });
  });
}
