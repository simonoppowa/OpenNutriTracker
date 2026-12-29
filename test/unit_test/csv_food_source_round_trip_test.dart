import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/meal_detail/util/hydrate_off_meal.dart';

import '../helpers/released_csv_reader.dart';

/// A CSV backup dropped what says where a food comes from: a corrected Open
/// Food Facts product was replaced by the original when opened after a
/// restore, and foods of BLS and the other databases were credited to
/// FoodData Central.
void main() {
  const columns = [
    'meal_detailed',
    'meal_backend_source',
    'meal_machine_translated_name',
  ];

  MealDBO roundTrip(MealDBO meal) => CsvDataExporter.parseIntakesFromCsv(
    CsvDataExporter.intakesToCsv([_intake(meal)]),
  ).single.meal;

  group('a food comes back from a CSV backup', () {
    for (final source in SPConst.foodSourceDisplayNames.keys) {
      test('of $source, credited to it', () {
        final meal = roundTrip(
          _meal(
            source: MealSourceDBO.fdc,
            detailed: false,
            backendSource: source,
          ),
        );

        expect(meal.source, MealSourceDBO.fdc);
        expect(meal.backendSource, source);
      });
    }

    for (final source in MealSourceDBO.values) {
      for (final flag in [true, false, null]) {
        test('of source ${source.name} with its flags $flag', () {
          final meal = _meal(
            source: source,
            detailed: flag,
            machineTranslatedName: flag,
          );

          expect(_json(roundTrip(meal)), _json(meal));
        });
      }
    }

    // Fails when the food gets a field the CSV has no column for.
    test('with every field the JSON backup has, except its photo', () {
      final meal = MealDBO(
        code: '1234567890123',
        name: 'Milk, whole',
        brands: 'Acme',
        thumbnailImageUrl: 'https://example.com/small.jpg',
        mainImageUrl: 'https://example.com/large.jpg',
        url: 'https://example.com/milk',
        mealQuantity: '1000',
        mealUnit: 'ml',
        servingQuantity: 250,
        servingUnit: 'ml',
        servingSize: '1 glass (250 ml)',
        source: MealSourceDBO.fdc,
        nutriments: MealNutrimentsDBO.fromJson({
          for (final (i, key) in _nutriments().toJson().keys.indexed)
            key: i + 0.5,
        }),
        localImagePath: 'meal_images/milk.webp',
        detailed: true,
        backendSource: 'bls',
        machineTranslatedName: true,
        dataVersion: MealDBO.currentDataVersion,
      );

      expect(_json(roundTrip(meal)), {..._json(meal), 'localImagePath': null});
    });
  });

  group('opening a restored Open Food Facts product', () {
    test('keeps a corrected one as it was corrected', () async {
      final restored = MealEntity.fromMealDBO(
        roundTrip(_meal(source: MealSourceDBO.off, detailed: true)),
      );

      // Null: nothing replaces the values.
      expect(
        await fetchDetailedOffMeal(restored, _FullRecord(), _NoProducts()),
        isNull,
      );
    });

    test('still completes one that was not corrected', () async {
      final restored = MealEntity.fromMealDBO(
        roundTrip(_meal(source: MealSourceDBO.off, detailed: false)),
      );

      final full = await fetchDetailedOffMeal(
        restored,
        _FullRecord(),
        _NoProducts(),
      );
      expect(full?.nutriments.energyKcal100, 999);
    });
  });

  group('files that differ', () {
    final milk = _meal(
      source: MealSourceDBO.fdc,
      detailed: true,
      backendSource: 'bls',
      machineTranslatedName: true,
    );

    List<List<String>> cells() => [
      for (final line in CsvDataExporter.intakesToCsv([
        _intake(milk),
      ]).trim().split('\n'))
        line.split(','),
    ];

    String csv(Iterable<Iterable<String>> rows) =>
        '${rows.map((row) => row.join(',')).join('\n')}\n';

    /// The restored food of a file whose cell in [column] is [value].
    MealDBO withCell(String column, String value) {
      final rows = cells();
      rows[1][rows[0].indexOf(column)] = value;
      return CsvDataExporter.parseIntakesFromCsv(csv(rows)).single.meal;
    }

    test('the columns come after all older ones', () {
      final header = cells().first;
      expect(
        columns.map(header.indexOf),
        everyElement(greaterThan(header.indexOf('logged_utc_offset_minutes'))),
      );
    });

    test('a file from before the columns is read as before', () {
      final rows = cells();
      final keep = [
        for (final (i, name) in rows[0].indexed)
          if (!columns.contains(name)) i,
      ];
      final meal = CsvDataExporter.parseIntakesFromCsv(
        csv([
          for (final row in rows) [for (final i in keep) row[i]],
        ]),
      ).single.meal;

      expect(_json(meal), {
        ..._json(milk),
        'detailed': null,
        'backendSource': null,
        'machineTranslatedName': null,
      });
    });

    test('the columns may stand in any order', () {
      final parsed = CsvDataExporter.parseIntakesFromCsv(
        csv(cells().map((row) => row.reversed)),
      ).single;

      expect(parsed.id, 'intake-1');
      expect(_json(parsed.meal), _json(milk));
    });

    test('a database this version does not know is kept, as in the JSON', () {
      expect(withCell('meal_backend_source', 'newdb').backendSource, 'newdb');
    });

    test('an unknown source leaves the database alone', () {
      final meal = withCell('meal_source', 'something');
      expect(meal.source, MealSourceDBO.unknown);
      expect(meal.backendSource, 'bls');
    });

    test('an empty cell is no value', () {
      expect(withCell('meal_backend_source', '').backendSource, isNull);
      expect(withCell('meal_detailed', '').detailed, isNull);
      expect(
        withCell('meal_machine_translated_name', '').machineTranslatedName,
        isNull,
      );
    });

    for (final (cell, expected) in [
      ('1', true),
      ('1.0', true),
      ('TRUE', true),
      ('0', false),
      ('False', false),
      ('maybe', null),
    ]) {
      test('a flag of "$cell" reads as $expected', () {
        expect(withCell('meal_detailed', cell).detailed, expected);
        expect(
          withCell('meal_machine_translated_name', cell).machineTranslatedName,
          expected,
        );
      });
    }

    test('release 2.7.0 reads a new file and ignores the columns', () {
      final other = _meal(source: MealSourceDBO.off, detailed: true);
      final parsed = ReleasedCsvReader.parseIntakesFromCsv(
        CsvDataExporter.intakesToCsv([
          _intake(milk),
          _intake(other, id: 'intake-2'),
        ]),
      );

      expect(parsed.map((i) => i.id), ['intake-1', 'intake-2']);
      expect(parsed.map((i) => i.amount), [150, 150]);
      expect(parsed.map((i) => i.dateTime), everyElement(_loggedAt));
      for (final (i, meal) in [milk, other].indexed) {
        expect(_json(parsed[i].meal), {
          ..._json(meal),
          'detailed': null,
          'backendSource': null,
          'machineTranslatedName': null,
        });
      }
    });
  });
}

final _loggedAt = DateTime(2026, 12, 20, 8, 15);

Map<String, dynamic> _json(MealDBO meal) => {
  ...meal.toJson(),
  'nutriments': meal.nutriments.toJson(),
};

IntakeDBO _intake(MealDBO meal, {String id = 'intake-1'}) => IntakeDBO(
  id: id,
  unit: 'g',
  amount: 150,
  type: IntakeTypeDBO.breakfast,
  meal: meal,
  dateTime: _loggedAt,
);

MealDBO _meal({
  required MealSourceDBO source,
  bool? detailed,
  String? backendSource,
  bool? machineTranslatedName,
}) => MealDBO(
  code: '1234567890123',
  name: 'Milk',
  brands: null,
  thumbnailImageUrl: null,
  mainImageUrl: null,
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: null,
  servingSize: null,
  source: source,
  nutriments: _nutriments(),
  detailed: detailed,
  backendSource: backendSource,
  machineTranslatedName: machineTranslatedName,
  dataVersion: MealDBO.currentDataVersion,
);

MealNutrimentsDBO _nutriments({double kcal = 61}) => MealNutrimentsDBO(
  energyKcal100: kcal,
  carbohydrates100: 4.8,
  fat100: 3.3,
  proteins100: 3.2,
  sugars100: null,
  saturatedFat100: null,
  fiber100: null,
);

/// Holds the original record, which differs from what was logged.
class _FullRecord extends Fake implements RemoteSearchCacheDataSource {
  @override
  MealDBO? getDetailedByBarcode(String barcode) => MealDBO(
    code: barcode,
    name: 'Milk',
    brands: null,
    thumbnailImageUrl: null,
    mainImageUrl: null,
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: null,
    servingSize: null,
    source: MealSourceDBO.off,
    nutriments: _nutriments(kcal: 999),
    detailed: true,
  );
}

class _NoProducts extends Fake implements ProductsRepository {}
