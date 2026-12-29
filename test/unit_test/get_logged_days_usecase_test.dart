import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/logged_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_logged_days_usecase.dart';

import '../helpers/fake_hive_db_provider.dart';

// #1507: tells a day with nothing logged from one that measured zero, and a
// food without a value from one measured at 0 g.

class _StubIntakeRepository extends IntakeRepository {
  _StubIntakeRepository(this._intakes)
    : super(IntakeDataSource(FakeHiveDBProvider()));

  final List<IntakeDBO> _intakes;

  @override
  Future<List<IntakeDBO>> getAllIntakesDBO() async => _intakes;
}

IntakeDBO _intake(
  DateTime at, {
  double? kcal,
  double? carbs,
  double? fat,
  double? protein,
}) => IntakeDBO(
  id: at.toIso8601String(),
  unit: 'g',
  amount: 100,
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
    nutriments: MealNutrimentsDBO(
      energyKcal100: kcal,
      carbohydrates100: carbs,
      fat100: fat,
      proteins100: protein,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
  ),
  dateTime: at,
);

Future<Map<String, LoggedDayEntity>> _days(
  List<IntakeDBO> intakes, {
  int offset = 0,
}) =>
    GetLoggedDaysUsecase(_StubIntakeRepository(intakes)).getLoggedDays(offset);

void main() {
  test('counts the entries of a day and those with each value', () async {
    final days = await _days([
      _intake(DateTime(2026, 8, 20, 8), kcal: 250, carbs: 30, fat: 5),
      _intake(DateTime(2026, 8, 20, 9), kcal: 0, carbs: 0, fat: 0, protein: 0),
      _intake(DateTime(2026, 8, 20, 10), kcal: 100),
      _intake(DateTime(2026, 8, 20, 11)),
    ]);

    expect(days, {
      '2026-08-20': const LoggedDayEntity(
        entries: 4,
        withEnergy: 3,
        withCarbs: 2,
        withFat: 2,
        withProtein: 1,
      ),
    });
  });

  test('a value that is not a number is a missing one', () async {
    final days = await _days([
      _intake(DateTime(2026, 8, 20, 8), kcal: double.nan, fat: double.infinity),
    ]);

    expect(days['2026-08-20']!.entries, 1);
    expect(days['2026-08-20']!.withEnergy, 0);
    expect(days['2026-08-20']!.withFat, 0);
  });

  test('entries go to the day the boundary lists them on', () async {
    final intakes = [
      _intake(DateTime(2026, 8, 20, 22), kcal: 100),
      _intake(DateTime(2026, 8, 21, 2), kcal: 100),
    ];

    expect((await _days(intakes)).keys, ['2026-08-20', '2026-08-21']);

    final shifted = await _days(intakes, offset: 4 * 60);
    expect(shifted.keys, ['2026-08-20']);
    expect(shifted['2026-08-20']!.entries, 2);
  });

  test('no entries name no days', () async {
    expect(await _days(const []), isEmpty);
  });
}
