import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

MealDBO _meal({
  required String code,
  MealSourceDBO source = MealSourceDBO.off,
  double kcal = 100,
}) => MealDBO(
  code: code,
  name: code,
  brands: null,
  thumbnailImageUrl: null,
  mainImageUrl: null,
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsDBO(
    energyKcal100: kcal,
    carbohydrates100: 10,
    fat100: 2,
    proteins100: 5,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: source,
);

IntakeDBO _intake(
  String id,
  MealDBO meal,
  DateTime at, {
  int? utcOffsetMinutes,
}) => IntakeDBO(
  id: id,
  unit: 'g',
  amount: 100,
  type: IntakeTypeDBO.lunch,
  meal: meal,
  dateTime: at,
  loggedUtcOffsetMinutes: utcOffsetMinutes,
);

void main() {
  group('IntakeDataSource.getRecentlyAddedIntake', () {
    late Box<IntakeDBO> box;
    late IntakeDataSource dataSource;

    setUpAll(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      Hive.init('.');
      registerHiveAdaptersOnce();
    });

    setUp(() async {
      box = await Hive.openBox<IntakeDBO>(
        'recent_intake_${DateTime.now().microsecondsSinceEpoch}',
      );
      dataSource = IntakeDataSource(FakeHiveDBProvider(intakeBox: box));
    });

    tearDown(() async {
      await box.deleteFromDisk();
    });

    test('orders entries newest first regardless of meal source', () async {
      await box.addAll([
        _intake(
          'old-custom',
          _meal(code: 'c1', source: MealSourceDBO.custom),
          DateTime.utc(2025, 1, 1),
        ),
        _intake(
          'new-off',
          _meal(code: 'o1', source: MealSourceDBO.off),
          DateTime.utc(2025, 1, 3),
        ),
        _intake(
          'mid-off',
          _meal(code: 'o2', source: MealSourceDBO.off),
          DateTime.utc(2025, 1, 2),
        ),
      ]);

      final recent = await dataSource.getRecentlyAddedIntake();

      expect(recent.map((i) => i.id), ['new-off', 'mid-off', 'old-custom']);
    });

    test('keeps only the latest entry per meal', () async {
      final meal = _meal(code: 'c1', source: MealSourceDBO.custom);
      await box.addAll([
        _intake('first', meal, DateTime.utc(2025, 1, 1)),
        _intake('second', meal, DateTime.utc(2025, 1, 2)),
      ]);

      final recent = await dataSource.getRecentlyAddedIntake();

      expect(recent.map((i) => i.id), ['second']);
    });

    // Every entry logged from a past day in the Diary is stamped with that
    // day's midnight, so entries often share a timestamp (#506).
    test('of two entries logged for the same time, the one added last is '
        'offered', () async {
      final day = DateTime.utc(2025, 1, 1);
      await box.addAll([
        _intake('as-found', _meal(code: 'o1', kcal: 400), day),
        _intake('corrected', _meal(code: 'o1', kcal: 250), day),
      ]);

      final recent = await dataSource.getRecentlyAddedIntake();

      expect(recent.map((i) => i.id), ['corrected']);
      expect(recent.single.meal.nutriments.energyKcal100, 250);
    });

    test('a food logged from Home and corrected from the Diary that day is '
        'offered corrected', () async {
      await box.addAll([
        _intake(
          'home-0800',
          _meal(code: 'o1', kcal: 400),
          DateTime(2025, 1, 1, 8),
        ),
        _intake('diary', _meal(code: 'o1', kcal: 250), DateTime(2025, 1, 1)),
      ]);

      final recent = await dataSource.getRecentlyAddedIntake();

      expect(recent.map((i) => i.id), ['diary']);
    });

    // Tapping a day in the Diary gives its midnight in UTC, swiping to it the
    // local one.
    test('a day tapped and the same day swiped to count as one day', () async {
      await box.addAll([
        _intake('tapped', _meal(code: 'o1'), DateTime.utc(2025, 1, 1)),
        _intake(
          'swiped',
          _meal(code: 'o1'),
          DateTime.utc(2024, 12, 31, 22).toLocal(),
          utcOffsetMinutes: 120,
        ),
      ]);

      final recent = await dataSource.getRecentlyAddedIntake();

      expect(recent.map((i) => i.id), ['swiped']);
    });

    // List.sort is only stable by accident on short lists, so this needs a
    // history longer than its insertion-sort limit of 32.
    test('foods logged for the same time are listed last added first, in a '
        'long history too', () async {
      final day = DateTime.utc(2025, 1, 1);
      await box.addAll([
        for (var i = 0; i < 100; i++) _intake('$i', _meal(code: 'o$i'), day),
      ]);

      final recent = await dataSource.getRecentlyAddedIntake();

      expect(recent.map((i) => i.id), [for (var i = 99; i >= 0; i--) '$i']);
    });

    test('an entry added last for an earlier day does not go first', () async {
      await box.addAll([
        _intake('today', _meal(code: 'o1'), DateTime.utc(2025, 1, 2)),
        _intake('backfilled', _meal(code: 'o1'), DateTime.utc(2025, 1, 1)),
        _intake('other', _meal(code: 'o2'), DateTime.utc(2025, 1, 1)),
      ]);

      final recent = await dataSource.getRecentlyAddedIntake();

      expect(recent.map((i) => i.id), ['today', 'other']);
    });

    test('respects the number limit after ordering', () async {
      await box.addAll([
        _intake(
          'a',
          _meal(code: 'a', source: MealSourceDBO.off),
          DateTime.utc(2025, 1, 1),
        ),
        _intake(
          'b',
          _meal(code: 'b', source: MealSourceDBO.custom),
          DateTime.utc(2025, 1, 2),
        ),
        _intake(
          'c',
          _meal(code: 'c', source: MealSourceDBO.off),
          DateTime.utc(2025, 1, 3),
        ),
      ]);

      final recent = await dataSource.getRecentlyAddedIntake(number: 2);

      expect(recent.map((i) => i.id), ['c', 'b']);
    });
  });
}
