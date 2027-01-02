import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';
import 'package:opennutritracker/features/trends/domain/entity/nutrient_day_entity.dart';
import 'package:opennutritracker/features/trends/domain/entity/trends_nutrient.dart';
import 'package:opennutritracker/features/trends/domain/usecase/get_nutrient_days_usecase.dart';

import '../helpers/fake_hive_db_provider.dart';

// #1507: the per-day nutrient totals behind the Trends nutrient chart. A food
// without a value is unknown, not zero, and a day without entries is neither.

class _StubIntakeRepository extends IntakeRepository {
  _StubIntakeRepository(this._intakes)
    : super(IntakeDataSource(FakeHiveDBProvider()));

  final List<IntakeDBO> _intakes;

  @override
  Future<List<IntakeDBO>> getAllIntakesDBO() async => _intakes;
}

IntakeDBO _intake(
  DateTime at, {
  double amount = 100,
  MealNutrimentsDBO? nutriments,
  double? fiber,
}) => IntakeDBO(
  id: at.toIso8601String(),
  unit: 'g',
  amount: amount,
  type: IntakeTypeDBO.snack,
  meal: MealDBO(
    code: null,
    name: 'Food',
    brands: null,
    thumbnailImageUrl: null,
    mainImageUrl: null,
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: 'g',
    servingSize: null,
    source: MealSourceDBO.custom,
    nutriments:
        nutriments ??
        MealNutrimentsDBO(
          energyKcal100: 100,
          carbohydrates100: null,
          fat100: null,
          proteins100: null,
          sugars100: null,
          saturatedFat100: null,
          fiber100: fiber,
        ),
  ),
  dateTime: at,
);

/// Every stored nutrient at a value of its own, so a swapped field shows.
MealNutrimentsDBO _everyNutrient() => MealNutrimentsDBO(
  energyKcal100: 999,
  carbohydrates100: 1,
  fat100: 2,
  proteins100: 3,
  fiber100: 4,
  sugars100: 5,
  saturatedFat100: 6,
  monounsaturatedFat100: 7,
  polyunsaturatedFat100: 8,
  transFat100: 9,
  cholesterol100: 10,
  sodium100: 11,
  potassium100: 12,
  calcium100: 13,
  magnesium100: 14,
  iron100: 15,
  zinc100: 16,
  phosphorus100: 17,
  vitaminA100: 18,
  vitaminC100: 19,
  vitaminD100: 20,
  vitaminB6100: 21,
  vitaminB12100: 22,
  niacin100: 23,
  thiamin100: 24,
  riboflavin100: 25,
  pantothenicAcid100: 26,
  folateTotal100: 27,
  vitaminE100: 28,
  vitaminK100: 29,
  copper100: 30,
  manganese100: 31,
  selenium100: 32,
);

Future<Map<String, NutrientDayEntity>> _days(
  List<IntakeDBO> intakes, {
  int offset = 0,
}) => GetNutrientDaysUsecase(
  _StubIntakeRepository(intakes),
).getNutrientDays(offset);

void main() {
  const fiber = TrendsNutrient.fiber;

  test('no entries: no days', () async {
    expect(await _days([]), isEmpty);
  });

  test('sums amount times the value per 100 over the day', () async {
    final days = await _days([
      _intake(DateTime(2026, 8, 20, 8), amount: 200, fiber: 5),
      _intake(DateTime(2026, 8, 20, 19), amount: 50, fiber: 8),
      _intake(DateTime(2026, 8, 21, 8), fiber: 1),
    ]);

    expect(days.keys, {'2026-08-20', '2026-08-21'});
    expect(days['2026-08-20']!.totalOf(fiber), closeTo(14, 1e-9));
    expect(days['2026-08-20']!.isIncomplete(fiber), isFalse);
    expect(days['2026-08-21']!.totalOf(fiber), closeTo(1, 1e-9));
  });

  test('only foods without the value: logged, but no total', () async {
    final day = (await _days([
      _intake(DateTime(2026, 8, 20, 8)),
      _intake(DateTime(2026, 8, 20, 9)),
    ]))['2026-08-20']!;

    expect(day.totalOf(fiber), isNull);
    expect(day.isIncomplete(fiber), isTrue);
  });

  test('known and unknown foods: the known sum, marked incomplete', () async {
    final day = (await _days([
      _intake(DateTime(2026, 8, 20, 8), fiber: 6),
      _intake(DateTime(2026, 8, 20, 9)),
    ]))['2026-08-20']!;

    expect(day.totalOf(fiber), closeTo(6, 1e-9));
    expect(day.isIncomplete(fiber), isTrue);
  });

  test('a measured zero is a complete total of zero', () async {
    final day = (await _days([
      _intake(DateTime(2026, 8, 20, 8), fiber: 0),
    ]))['2026-08-20']!;

    expect(day.totalOf(fiber), 0);
    expect(day.isIncomplete(fiber), isFalse);
  });

  test('a stored NaN or infinite value is unknown, as elsewhere', () async {
    final day = (await _days([
      _intake(DateTime(2026, 8, 20, 8), fiber: double.nan),
      _intake(DateTime(2026, 8, 20, 9), fiber: double.infinity),
      _intake(DateTime(2026, 8, 20, 10), fiber: 3),
    ]))['2026-08-20']!;

    expect(day.totalOf(fiber), closeTo(3, 1e-9));
    expect(day.isIncomplete(fiber), isTrue);
  });

  test('an entry before the day start counts for the day before', () async {
    final intakes = [_intake(DateTime(2026, 8, 21, 2, 30), fiber: 3)];

    expect((await _days(intakes)).keys, {'2026-08-21'});
    expect((await _days(intakes, offset: 4 * 60)).keys, {'2026-08-20'});
    expect((await _days(intakes, offset: 2 * 60)).keys, {'2026-08-21'});
  });

  test('an entry added from the Diary stays on its day', () async {
    final days = await _days([
      _intake(DateTime.utc(2026, 8, 21), fiber: 3),
    ], offset: 4 * 60);

    expect(days.keys, {'2026-08-21'});
  });

  test('entries around a clock change stay on their calendar day', () async {
    // Europe/Berlin springs forward on 2026-03-29 and falls back on
    // 2025-10-26; `just test_dst` runs this file there.
    for (final changeDay in [DateTime(2026, 3, 29), DateTime(2025, 10, 26)]) {
      final DateTime(:year, :month, :day) = changeDay;
      final days = await _days([
        _intake(DateTime(year, month, day - 1, 23, 30), fiber: 1),
        _intake(DateTime(year, month, day, 0, 30), fiber: 2),
        _intake(DateTime(year, month, day, 23, 30), fiber: 4),
        _intake(DateTime(year, month, day + 1, 0, 30), fiber: 8),
      ]);
      expect(
        [for (final d in days.values) d.totalOf(fiber)],
        [1, 6, 8],
        reason: '$changeDay',
      );
    }
  });

  test('every nutrient reads its own stored field', () async {
    final day = (await _days([
      _intake(DateTime(2026, 8, 20, 8), nutriments: _everyNutrient()),
    ]))['2026-08-20']!;

    expect(
      {for (final n in TrendsNutrient.values) n: day.totalOf(n)?.round()},
      {
        TrendsNutrient.carbs: 1,
        TrendsNutrient.fat: 2,
        TrendsNutrient.protein: 3,
        TrendsNutrient.fiber: 4,
        TrendsNutrient.sugar: 5,
        TrendsNutrient.saturatedFat: 6,
        TrendsNutrient.monounsaturatedFat: 7,
        TrendsNutrient.polyunsaturatedFat: 8,
        TrendsNutrient.transFat: 9,
        TrendsNutrient.cholesterol: 10,
        TrendsNutrient.sodium: 11,
        TrendsNutrient.potassium: 12,
        TrendsNutrient.calcium: 13,
        TrendsNutrient.magnesium: 14,
        TrendsNutrient.iron: 15,
        TrendsNutrient.zinc: 16,
        TrendsNutrient.phosphorus: 17,
        TrendsNutrient.vitaminA: 18,
        TrendsNutrient.vitaminC: 19,
        TrendsNutrient.vitaminD: 20,
        TrendsNutrient.vitaminB6: 21,
        TrendsNutrient.vitaminB12: 22,
        TrendsNutrient.niacin: 23,
        TrendsNutrient.thiamin: 24,
        TrendsNutrient.riboflavin: 25,
        TrendsNutrient.pantothenicAcid: 26,
        TrendsNutrient.folateTotal: 27,
        TrendsNutrient.vitaminE: 28,
        TrendsNutrient.vitaminK: 29,
        TrendsNutrient.copper: 30,
        TrendsNutrient.manganese: 31,
        TrendsNutrient.selenium: 32,
      },
    );
  });

  test("the totals are the Diary panel's", () async {
    final intakes = [
      _intake(
        DateTime(2026, 8, 20, 8),
        amount: 137,
        nutriments: _everyNutrient(),
      ),
      _intake(DateTime(2026, 8, 20, 9), amount: 41, fiber: 2.7),
    ];
    final day = (await _days(intakes))['2026-08-20']!;
    final panel = NutrientPanelTotals.fromIntakes([
      for (final dbo in intakes) IntakeEntity.fromIntakeDBO(dbo),
    ]);

    expect(day.totalOf(TrendsNutrient.fiber), closeTo(panel.fiberG, 1e-9));
    expect(day.totalOf(TrendsNutrient.sodium), closeTo(panel.sodiumMg, 1e-9));
    expect(
      day.totalOf(TrendsNutrient.saturatedFat),
      closeTo(panel.saturatedFatG, 1e-9),
    );
    expect(day.totalOf(TrendsNutrient.sugar), closeTo(panel.sugarG, 1e-9));
    expect(day.totalOf(TrendsNutrient.calcium), closeTo(panel.calciumMg, 1e-9));
    expect(day.totalOf(TrendsNutrient.iron), closeTo(panel.ironMg, 1e-9));
    expect(
      day.totalOf(TrendsNutrient.potassium),
      closeTo(panel.potassiumMg, 1e-9),
    );
    expect(
      day.totalOf(TrendsNutrient.vitaminD),
      closeTo(panel.vitaminDMcg, 1e-9),
    );
    expect(
      day.totalOf(TrendsNutrient.vitaminB12),
      closeTo(panel.vitaminB12Mcg, 1e-9),
    );
    expect(
      day.totalOf(TrendsNutrient.magnesium),
      closeTo(panel.magnesiumMg, 1e-9),
    );
  });

  test('ten years of entries stay cheap', () async {
    final nutriments = _everyNutrient();
    final intakes = [
      for (var d = 0; d < 3650; d++)
        for (var i = 0; i < 10; i++)
          _intake(DateTime(2016, 1, 1 + d, 7 + i, 5), nutriments: nutriments),
    ];
    final watch = Stopwatch()..start();
    final days = await _days(intakes);
    watch.stop();
    printOnFailure('${intakes.length} entries in ${watch.elapsed}');

    expect(days, hasLength(3650));
    // Generous on purpose: it fails on a pass per day, not on a busy machine.
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });
}
