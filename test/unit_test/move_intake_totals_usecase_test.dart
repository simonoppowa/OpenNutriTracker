import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/move_intake_totals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// The goal a day that was never tracked starts from, and what was asked
/// of it.
class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  final activitiesParams = <double?>[];

  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async {
    activitiesParams.add(totalKcalActivitiesParam);
    return 2100;
  }
}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 260;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 70;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 105;
}

/// [grams] of a bar with 500 kcal, 60 g carbs, 30 g fat and 5 g protein
/// per 100 g, eaten at [dateTime].
IntakeEntity _bar(DateTime dateTime, {double grams = 40}) => IntakeEntity(
  id: 'bar',
  unit: 'g',
  amount: grams,
  type: IntakeTypeEntity.snack,
  meal: MealEntity(
    code: null,
    name: 'Chocolate bar',
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: 100,
    servingUnit: 'g',
    servingSize: null,
    nutriments: MealNutrimentsEntity(
      energyKcal100: 500,
      carbohydrates100: 60,
      fat100: 30,
      proteins100: 5,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceEntity.custom,
  ),
  dateTime: dateTime,
);

TrackedDayDBO _row(DateTime day, {required double kcal}) => TrackedDayDBO(
  day: day,
  calorieGoal: 2000,
  caloriesTracked: kcal,
  carbsGoal: 250,
  carbsTracked: kcal * 0.12,
  fatGoal: 70,
  fatTracked: kcal * 0.06,
  proteinGoal: 100,
  proteinTracked: kcal * 0.01,
);

/// The story behind the use case: a chocolate bar eaten at 20:00 on the
/// 12th is typed in at 01:00 on the 13th, lands on the 13th, and is then
/// given the time it was eaten. Its 200 kcal have to follow it to the 12th.
void main() {
  var boxTag = 0;

  late Box<TrackedDayDBO> trackedDayBox;
  late ConfigDataSource configDataSource;
  late _KcalGoal kcalGoal;
  late MoveIntakeTotalsUsecase usecase;

  final typedIn = DateTime(2026, 12, 13, 1);
  final eaten = DateTime(2026, 12, 12, 20);

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    final tag = boxTag++;
    trackedDayBox = await Hive.openBox<TrackedDayDBO>(
      'move_totals_day_$tag',
      bytes: Uint8List(0),
    );
    final db = FakeHiveDBProvider(
      configBox: await Hive.openBox<ConfigDBO>(
        'move_totals_config_$tag',
        bytes: Uint8List(0),
      ),
      trackedDayBox: trackedDayBox,
    );
    configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();
    kcalGoal = _KcalGoal();
    usecase = MoveIntakeTotalsUsecase(
      AddTrackedDayUsecase(TrackedDayRepository(TrackedDayDataSource(db))),
      GetConfigUsecase(ConfigRepository(configDataSource)),
      kcalGoal,
      _MacroGoal(),
    );
  });

  group('dayMovedTo', () {
    test('names the day a new date lists the entry under', () async {
      expect(
        await usecase.dayMovedTo(_bar(typedIn), _bar(eaten)),
        DateTime(2026, 12, 12),
      );
    });

    test('a new time on the same day moves nothing', () async {
      expect(
        await usecase.dayMovedTo(
          _bar(DateTime(2026, 12, 12, 9)),
          _bar(DateTime(2026, 12, 12, 20)),
        ),
        isNull,
      );
      expect(await usecase.dayMovedTo(_bar(eaten), _bar(eaten)), isNull);
    });

    test('a day label and a moment on that day are the same day', () async {
      // Adding from the Diary stores the bare date; giving that entry a
      // time of day leaves it where it is.
      expect(
        await usecase.dayMovedTo(
          _bar(DateTime.utc(2026, 12, 12)),
          _bar(DateTime(2026, 12, 12, 20)),
        ),
        isNull,
      );
    });

    test(
      'under a day boundary the Diary\'s day decides, not the date',
      () async {
        await configDataSource.setConfigDayStartOffset(4, 0);

        // 23:00 on the 12th and 01:00 on the 13th are both the diary's 12th.
        expect(
          await usecase.dayMovedTo(
            _bar(DateTime(2026, 12, 12, 23)),
            _bar(typedIn),
          ),
          isNull,
        );
        // 03:00 and 05:00 on the 13th are a calendar date but two days.
        expect(
          await usecase.dayMovedTo(
            _bar(DateTime(2026, 12, 13, 3)),
            _bar(DateTime(2026, 12, 13, 5)),
          ),
          DateTime(2026, 12, 13),
        );
      },
    );
  });

  group('move', () {
    test('takes the totals off the day it left and onto the other', () async {
      await trackedDayBox.put('2026-12-12', _row(eaten, kcal: 1500));
      await trackedDayBox.put('2026-12-13', _row(typedIn, kcal: 200));

      await usecase.move(
        fromDay: DateTime(2026, 12, 13),
        before: _bar(typedIn),
        after: _bar(eaten),
      );

      final the12th = trackedDayBox.get('2026-12-12')!;
      final the13th = trackedDayBox.get('2026-12-13')!;
      expect(the13th.caloriesTracked, closeTo(0, 1e-9));
      expect(the13th.carbsTracked, closeTo(0, 1e-9));
      expect(the13th.fatTracked, closeTo(0, 1e-9));
      expect(the13th.proteinTracked, closeTo(0, 1e-9));
      expect(the12th.caloriesTracked, closeTo(1700, 1e-9));
      expect(the12th.carbsTracked, closeTo(1500 * 0.12 + 24, 1e-9));
      expect(the12th.fatTracked, closeTo(1500 * 0.06 + 12, 1e-9));
      expect(the12th.proteinTracked, closeTo(1500 * 0.01 + 2, 1e-9));
      // Goals belong to the days, not to the entry.
      expect(the12th.calorieGoal, 2000);
      expect(the13th.calorieGoal, 2000);
    });

    test(
      'an amount changed in the same edit arrives with the new amount',
      () async {
        await trackedDayBox.put('2026-12-12', _row(eaten, kcal: 1500));
        await trackedDayBox.put('2026-12-13', _row(typedIn, kcal: 200));

        await usecase.move(
          fromDay: DateTime(2026, 12, 13),
          before: _bar(typedIn),
          after: _bar(eaten, grams: 60),
        );

        expect(
          trackedDayBox.get('2026-12-13')!.caloriesTracked,
          closeTo(0, 1e-9),
        );
        expect(
          trackedDayBox.get('2026-12-12')!.caloriesTracked,
          closeTo(1800, 1e-9),
        );
      },
    );

    test('a day that was never tracked gets its row first', () async {
      await trackedDayBox.put('2026-12-13', _row(typedIn, kcal: 200));

      await usecase.move(
        fromDay: DateTime(2026, 12, 13),
        before: _bar(typedIn),
        after: _bar(eaten),
      );

      final the12th = trackedDayBox.get('2026-12-12')!;
      expect(the12th.day, DateTime(2026, 12, 12));
      expect(the12th.caloriesTracked, closeTo(200, 1e-9));
      expect(the12th.calorieGoal, 2100);
      expect(the12th.carbsGoal, 260);
      expect(the12th.fatGoal, 70);
      expect(the12th.proteinGoal, 105);
      // Without today's activities: none were logged on a day with no row.
      expect(kcalGoal.activitiesParams, [0]);
    });

    test('under a day boundary the totals go to the Diary\'s day', () async {
      await configDataSource.setConfigDayStartOffset(4, 0);
      await trackedDayBox.put('2026-12-11', _row(eaten, kcal: 900));
      await trackedDayBox.put('2026-12-12', _row(eaten, kcal: 200));

      // Moved to 01:30 on the 12th, which the Diary lists under the 11th.
      await usecase.move(
        fromDay: DateTime(2026, 12, 12),
        before: _bar(DateTime(2026, 12, 12, 23)),
        after: _bar(DateTime(2026, 12, 12, 1, 30)),
      );

      expect(
        trackedDayBox.get('2026-12-12')!.caloriesTracked,
        closeTo(0, 1e-9),
      );
      expect(
        trackedDayBox.get('2026-12-11')!.caloriesTracked,
        closeTo(1100, 1e-9),
      );
      expect(trackedDayBox.containsKey('2026-12-13'), isFalse);
    });
  });
}
