import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/core/utils/csv_meal_importer.dart';
import 'package:opennutritracker/core/utils/csv_recipe_importer.dart';

/// What Dart reads as a number, but no file can mean.
const _notFinite = [
  'NaN',
  'Infinity',
  '-Infinity',
  '+Infinity',
  '1e999',
  '-1e999',
  '"1,5e999"',
];

/// A CSV of [columns] with one row per entry of [rows], blank where a row
/// has no value.
String _csv(List<String> columns, List<Map<String, String>> rows) => [
  columns.join(','),
  for (final row in rows) [for (final c in columns) row[c] ?? ''].join(','),
  '',
].join('\n');

void main() {
  group('CsvMealImporter', () {
    const good = {'name': 'Good', 'kcal_per_100g': '95'};

    // The second row is fine, so each case also shows that only the bad one
    // is left out.
    CsvImportResult parseWith(Map<String, String> fields) =>
        CsvMealImporter.parse(
          _csv(CsvMealImporter.orderedColumns, [
            {'name': 'Bad', 'kcal_per_100g': '95', ...fields},
            good,
          ]),
        );

    const nutrients = [
      'carbs_per_100g',
      'fat_per_100g',
      'protein_per_100g',
      'sugars_per_100g',
      'saturated_fat_per_100g',
      'fiber_per_100g',
    ];

    for (final value in _notFinite) {
      test('leaves out and names a row with $value', () {
        for (final column in ['kcal_per_100g', ...nutrients]) {
          final result = parseWith({column: value});
          expect(result.meals.map((m) => m.name), ['Good'], reason: column);
          expect(result.errors, ['Row 2: $column is not a number']);
        }
        final serving = parseWith({'serving_size': value});
        expect(serving.meals.map((m) => m.name), ['Good']);
        expect(serving.errors, [
          'Row 2: serving_size must be a positive number',
        ]);
      });
    }

    test('names every row when none of them is good', () {
      final result = CsvMealImporter.parse(
        _csv(CsvMealImporter.orderedColumns, [
          {'name': 'A', 'kcal_per_100g': 'NaN'},
          {'name': 'B', 'kcal_per_100g': ''},
          {'name': 'C', 'kcal_per_100g': '95', 'fat_per_100g': 'Infinity'},
        ]),
      );

      expect(result.meals, isEmpty);
      expect(result.errors, [
        'Row 2: kcal_per_100g is not a number',
        'Row 3: kcal_per_100g is not a number',
        'Row 4: fat_per_100g is not a number',
      ]);
    });

    test('other values import as before', () {
      final negative = parseWith({
        'kcal_per_100g': '-50',
        for (final column in nutrients) column: '-1',
      });
      expect(negative.errors, isEmpty);
      expect(negative.meals.first.nutriments.energyKcal100, -50);
      expect(negative.meals.first.nutriments.fiber100, -1);

      final notGiven = parseWith({'carbs_per_100g': '', 'fat_per_100g': 'abc'});
      expect(notGiven.errors, isEmpty);
      expect(notGiven.meals.first.nutriments.carbohydrates100, isNull);
      expect(notGiven.meals.first.nutriments.fat100, isNull);

      final large = parseWith({'kcal_per_100g': '1e300'});
      expect(large.errors, isEmpty);
      expect(large.meals.first.nutriments.energyKcal100, 1e300);
    });
  });

  group('CsvRecipeImporter', () {
    const ingredient = {
      'ingredient_name': 'Flour',
      'ingredient_amount': '200',
      'ingredient_unit': 'g',
      'ingredient_kcal_100': '340',
    };
    const good = {'recipe_name': 'Good', ...ingredient};

    CsvRecipeImportResult parseRows(List<Map<String, String>> rows) =>
        CsvRecipeImporter.parse(_csv(CsvRecipeImporter.orderedColumns, rows));

    CsvRecipeImportResult parseWith(Map<String, String> fields) => parseRows([
      {'recipe_name': 'Bad', ...ingredient, ...fields},
      good,
    ]);

    const nutrients = [
      'ingredient_carbs_100',
      'ingredient_fat_100',
      'ingredient_protein_100',
      'ingredient_sugars_100',
      'ingredient_sat_fat_100',
      'ingredient_fiber_100',
    ];

    for (final value in _notFinite) {
      test('leaves out and names a row with $value', () {
        void expectRefused(String column, String message) {
          final result = parseWith({column: value});
          expect(result.recipes.map((r) => r.recipe.name), [
            'Good',
          ], reason: column);
          expect(result.errors, ['Row 2: $message'], reason: column);
        }

        // A negative one is refused by the check for a positive amount.
        expectRefused(
          'ingredient_amount',
          value.startsWith('-')
              ? 'ingredient_amount is missing or not positive'
              : 'ingredient_amount is not a number',
        );
        for (final column in ['ingredient_kcal_100', ...nutrients]) {
          expectRefused(column, '$column is not a number');
        }
        expectRefused('recipe_servings', 'recipe_servings is not a number');
        expectRefused(
          'recipe_total_weight_g',
          'recipe_total_weight_g must be a positive finite number',
        );
      });
    }

    test('an empty or negative amount, or empty calories', () {
      for (final amount in ['', '-5', '0']) {
        expect(parseWith({'ingredient_amount': amount}).errors, [
          'Row 2: ingredient_amount is missing or not positive',
        ]);
      }
      expect(parseWith({'ingredient_kcal_100': ''}).errors, [
        'Row 2: ingredient_kcal_100 is not a number',
      ]);
    });

    test('a bad ingredient row leaves the other rows and the values of the '
        'recipe itself', () {
      final result = parseRows([
        {
          'recipe_name': 'Cake',
          ...ingredient,
          'recipe_servings': '8',
          'recipe_total_weight_g': '1500',
          'ingredient_fat_100': 'NaN',
        },
        {'recipe_name': 'Cake', ...ingredient, 'ingredient_name': 'Sugar'},
      ]);

      expect(result.errors, ['Row 2: ingredient_fat_100 is not a number']);
      final cake = result.recipes.single.recipe;
      expect(cake.ingredients.single.snapshotMeal.name, 'Sugar');
      expect(cake.servingsCount, 8);
      expect(cake.totalWeightG, 1500);
    });

    test('a recipe with only bad rows is not saved', () {
      final result = parseRows([
        {'recipe_name': 'Cake', ...ingredient, 'ingredient_amount': 'NaN'},
        {'recipe_name': 'Cake', ...ingredient, 'ingredient_kcal_100': '1e999'},
      ]);

      expect(result.recipes, isEmpty);
      expect(result.errors, hasLength(2));
    });

    test('numbers that only overflow once added up', () {
      void expectRefused(Map<String, String> fields) {
        final result = parseWith(fields);
        expect(result.recipes.map((r) => r.recipe.name), ['Good']);
        expect(result.errors, [
          'Recipe "Bad": the numbers are too large or too small',
        ]);
      }

      expectRefused({'ingredient_amount': '1e307', 'ingredient_unit': 'kg'});
      expectRefused({
        'ingredient_amount': '1e200',
        'ingredient_fiber_100': '1e200',
      });
      expectRefused({'recipe_total_weight_g': '1e-320'});
    });

    test('other values import as before', () {
      final result = parseWith({
        'recipe_servings': 'eight',
        'ingredient_kcal_100': '-50',
        'ingredient_carbs_100': '-1',
        'ingredient_fat_100': 'abc',
      });

      expect(result.errors, isEmpty);
      final recipe = result.recipes.first.recipe;
      expect(recipe.servingsCount, isNull);
      final flour = recipe.ingredients.single.snapshotMeal.nutriments;
      expect(flour.energyKcal100, -50);
      expect(flour.carbohydrates100, -1);
      expect(flour.fat100, isNull);
    });
  });

  // One file of the backup: its date column, its number columns, and how to
  // read it back as the dates of its rows.
  final backupFiles =
      <
        String,
        ({
          List<String> columns,
          String date,
          List<String> numbers,
          List<DateTime> Function(String csv) parse,
        })
      >{
        'diary': (
          columns: CsvDataExporter.intakeColumns,
          date: 'date_time',
          numbers: ['amount', 'meal_serving_quantity', 'kcal_per_100g'],
          parse: (csv) => [
            for (final intake in CsvDataExporter.parseIntakesFromCsv(csv))
              intake.dateTime,
          ],
        ),
        'activities': (
          columns: CsvDataExporter.userActivityColumns,
          date: 'date',
          numbers: ['duration', 'burned_kcal', 'mets', 'user_kcal'],
          parse: (csv) => [
            for (final a in CsvDataExporter.parseUserActivitiesFromCsv(csv))
              a.date,
          ],
        ),
        'tracked days': (
          columns: CsvDataExporter.trackedDayColumns,
          date: 'day',
          numbers: [
            'calorie_goal',
            'calories_tracked',
            'carbs_goal',
            'fat_tracked',
          ],
          parse: (csv) => [
            for (final day in CsvDataExporter.parseTrackedDaysFromCsv(csv))
              day.day,
          ],
        ),
      };

  backupFiles.forEach((name, file) {
    group('CSV backup, $name', () {
      List<DateTime> parse(List<Map<String, String>> rows) =>
          file.parse(_csv(file.columns, rows));
      final good = {file.date: '2026-06-01T12:30:00.000'};

      test('refuses a date that does not exist, wherever it stands', () {
        for (final date in [
          '',
          '2026-02-30',
          '2026-02-30T12:30:00.000',
          '2026-02-29T12:30:00.000',
          '2100-02-29',
          '2026-04-31',
          '2026-13-01',
          '2026-00-10',
          '2026-02-30T12:30:00.000Z',
          '2026-06-01T25:00:00.000',
        ]) {
          final bad = {file.date: date};
          for (final rows in [
            [bad],
            [good, bad],
            [bad, good],
          ]) {
            expect(
              () => parse(rows),
              throwsA(isA<FormatException>()),
              reason: '"$date"',
            );
          }
        }
      });

      test('reads every date that exists', () {
        for (final date in [
          '2028-02-29T12:30:00.000',
          '2000-02-29',
          '2026-12-31T23:59:59.999999',
          '2026-06-01T00:00:00.000Z',
          '2026-06-01',
        ]) {
          expect(
            parse([
              {file.date: date},
            ]),
            [DateTime.parse(date)],
          );
        }
        // Some zones skip midnight, or an hour of the night, when the clocks
        // go forward. Those days are real, whatever zone this runs in.
        for (var i = 0; i < 365; i++) {
          final day = DateTime.utc(
            2026,
            1,
            1 + i,
          ).toIso8601String().substring(0, 10);
          for (final time in ['T00:00:00.000', 'T02:30:00.000']) {
            expect(
              parse([
                {file.date: '$day$time'},
              ]),
              hasLength(1),
            );
          }
        }
      });

      test('refuses a number that is not real, but not a negative or empty '
          'one', () {
        for (final column in file.numbers) {
          for (final value in ['NaN', '1e999', '-1e999', '+Infinity']) {
            expect(
              () => parse([
                good,
                {...good, column: value},
              ]),
              throwsA(isA<FormatException>()),
              reason: '$column $value',
            );
          }
          for (final value in ['-5', '']) {
            expect(
              parse([
                {...good, column: value},
              ]),
              hasLength(1),
            );
          }
        }
      });
    });
  });

  // The files below are what the exporter of 2.4.0 wrote for entries with an
  // infinite value, such as a food from a meals CSV with `Infinity` in it.
  group('a backup of a build that wrote Infinity is read in full, with the '
      'value empty', () {
    test('diary', () {
      final columns = CsvDataExporter.intakeColumns
          .where((column) => column != 'logged_utc_offset_minutes')
          .toList();
      final intakes = CsvDataExporter.parseIntakesFromCsv(
        '${columns.join(',')}\n'
        'old,2026-06-01T12:30:00.000,lunch,Infinity,g,,Odd,,custom,100,g,,g,'
        ',,,,Infinity,,-Infinity,-3,100000000000000000000.0,1e-7,'
        ',,,,,,,,,,,,,,,,,,\n'
        'next,2026-06-01T18:00:00.000,dinner,100,g,,Rice,,custom,100,g,,g,'
        ',,,,130,,,,,,,,,,,,,,,,,,,,,,,,\n',
      );

      expect(intakes.map((i) => i.id), ['old', 'next']);
      expect(intakes.first.amount, 0);
      final nutriments = intakes.first.meal.nutriments;
      expect(nutriments.energyKcal100, isNull);
      expect(nutriments.fat100, isNull);
      expect(nutriments.proteins100, -3);
      expect(nutriments.sugars100, 1e20);
      expect(nutriments.saturatedFat100, 1e-7);
      // Written again, it is the same diary.
      final again = CsvDataExporter.parseIntakesFromCsv(
        CsvDataExporter.intakesToCsv(intakes),
      );
      expect(jsonEncode(again), jsonEncode(intakes));
    });

    test('activities', () {
      final activity = CsvDataExporter.parseUserActivitiesFromCsv(
        'id,date,duration,burned_kcal,activity_code,specific_activity,'
        'description,mets,tags,type,user_kcal,external_id,'
        'source_reported_kcal\n'
        'run,2026-06-01T18:00:00.000,Infinity,,12050,running,'
        '"running, 6 mph",9.8,a,running,,,\n',
      ).single;

      expect(activity.duration, 0);
      expect(activity.physicalActivityDBO.mets, 9.8);
    });

    test('tracked days', () {
      final day = CsvDataExporter.parseTrackedDaysFromCsv(
        '${CsvDataExporter.trackedDayColumns.join(',')}\n'
        '2026-06-01T00:00:00.000,2000,Infinity,250,,60,-Infinity,80,0\n',
      ).single;

      expect(day.calorieGoal, 2000);
      expect(day.caloriesTracked, 0);
      expect(day.fatTracked, isNull);
    });
  });
}
