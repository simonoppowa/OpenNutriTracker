import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/nutrient_goal_keys.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/features/diary_import/domain/mfp_nutrition_file.dart';
import 'package:opennutritracker/features/diary_import/domain/usecase/import_diary_history_usecase.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';
import 'mfp_test_file.dart';

class _FakeKcalGoal extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    dynamic userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async {
    askedFor.add(day);
    return 2000;
  }

  /// The day of each goal that was asked for, null where none was named.
  final askedFor = <DateTime?>[];
}

class _FakeMacroGoal extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 250;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 70;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 100;
}

/// Fails the write with the number [failAt], after having stored a part of
/// it, as a full disk can.
class _FailingIntakes extends IntakeRepository {
  _FailingIntakes(super.dataSource, this.box);

  final Box<IntakeDBO> box;
  int? failAt;
  var writes = 0;

  @override
  Future<void> upsertAllIntakeDBOs(List<IntakeDBO> intakeDBOs) async {
    if (++writes == failAt) {
      await super.upsertAllIntakeDBOs(intakeDBOs.take(1).toList());
      throw HiveError('disk full');
    }
    await super.upsertAllIntakeDBOs(intakeDBOs);
  }
}

class _FailingDays extends TrackedDayRepository {
  _FailingDays(super.dataSource);

  var failAdding = false;
  var failSumming = false;

  @override
  Future<void> addAllTrackedDays(List<TrackedDayDBO> trackedDaysDBO) async {
    if (failAdding) throw HiveError('disk full');
    await super.addAllTrackedDays(trackedDaysDBO);
  }

  @override
  Future<void> reconcileDayTracked(
    DateTime day,
    double calories,
    double carbs,
    double fat,
    double protein,
  ) async {
    if (failSumming) {
      // Only once: taking the batch back sums again.
      failSumming = false;
      throw HiveError('disk full');
    }
    await super.reconcileDayTracked(day, calories, carbs, fat, protein);
  }
}

const _meals = {
  'Breakfast': IntakeTypeEntity.breakfast,
  'Lunch': IntakeTypeEntity.lunch,
  'Supper': IntakeTypeEntity.dinner,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Box<ConfigDBO> configBox;
  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> dayBox;
  late Box<UserActivityDBO> activityBox;
  late Box<UserDBO> userBox;
  late FakeHiveDBProvider db;
  late ConfigDataSource config;
  late _FailingIntakes intakes;
  late _FailingDays days;
  late _FakeKcalGoal kcalGoal;
  late ImportDiaryHistoryUsecase usecase;

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    final tag = DateTime.now().microsecondsSinceEpoch;
    configBox = await Hive.openBox('diary_import_config_$tag');
    intakeBox = await Hive.openBox('diary_import_intake_$tag');
    dayBox = await Hive.openBox('diary_import_day_$tag');
    activityBox = await Hive.openBox('diary_import_activity_$tag');
    userBox = await Hive.openBox('diary_import_user_$tag');
    db = FakeHiveDBProvider(
      userBox: userBox,
      configBox: configBox,
      intakeBox: intakeBox,
      trackedDayBox: dayBox,
      userActivityBox: activityBox,
    );
    config = ConfigDataSource(db);
    await config.initializeConfig();
    intakes = _FailingIntakes(IntakeDataSource(db), intakeBox);
    days = _FailingDays(TrackedDayDataSource(db));
    kcalGoal = _FakeKcalGoal();
    usecase = ImportDiaryHistoryUsecase(
      intakes,
      days,
      ConfigRepository(config),
      kcalGoal,
      _FakeMacroGoal(),
    );
    DayBoundaryCalc.clock = () => DateTime(2024, 6, 15, 12);
  });

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    for (final box in [configBox, intakeBox, dayBox, activityBox, userBox]) {
      await box.deleteFromDisk();
    }
  });

  List<MfpMealEntry> entriesOf(List<String> lines) =>
      MfpNutritionFile.parse(mfpFile(lines)).entries;

  Future<DiaryImportResult> run(
    List<MfpMealEntry> entries, {
    bool completeDays = false,
    ProfileStamp? startedOn,
    void Function(int, int)? onProgress,
  }) => usecase.import(
    entries,
    mealTypes: _meals,
    startedOn: startedOn ?? ProfileStamp.now(),
    completeDays: completeDays,
    onProgress: onProgress,
  );

  /// An entry logged in the app itself.
  Future<void> logOwn(String id, DateTime at, {int? loggedUtcOffsetMinutes}) =>
      intakeBox.add(
        IntakeDBO(
          id: id,
          unit: 'g',
          amount: 100,
          type: IntakeTypeDBO.lunch,
          dateTime: at,
          loggedUtcOffsetMinutes: loggedUtcOffsetMinutes,
          meal: MealDBO(
            code: id,
            name: id,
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
              energyKcal100: 100,
              carbohydrates100: 10,
              fat100: 2,
              proteins100: 5,
              sugars100: null,
              saturatedFat100: null,
              fiber100: null,
            ),
            source: MealSourceDBO.custom,
          ),
        ),
      );

  final twoDays = [
    mfpLine('2024-03-04', 'Breakfast', kcal: '300.0'),
    mfpLine('2024-03-04', 'Supper', kcal: '700.0', fat: ''),
    mfpLine('2024-03-05', 'Lunch', kcal: '450.0'),
  ];

  test('writes each line as an entry with the values of the file', () async {
    final result = await run(entriesOf(twoDays));

    expect(result.finished, isTrue);
    expect(result.entries, 3);
    expect(result.days, 2);
    final supper = intakeBox.values.singleWhere(
      (intake) => intake.meal.name == 'Supper',
    );
    expect(supper.type, IntakeTypeDBO.dinner);
    expect(supper.dateTime, DateTime.utc(2024, 3, 4));
    expect(supper.amount, 100);
    expect(supper.meal.source, MealSourceDBO.custom);
    expect(supper.meal.nutriments.energyKcal100, 700);
    expect(supper.meal.nutriments.fat100, isNull);
    final row = dayBox.get('2024-03-04')!;
    expect(row.caloriesTracked, 1000);
    expect(row.carbsTracked, 120);
    expect(row.fatTracked, 10);
    expect(row.proteinTracked, 80);
  });

  test('a second import doubles nothing', () async {
    final entries = entriesOf(twoDays);
    await run(entries);
    final plan = await usecase.plan(entries);
    expect(plan.newDays, isEmpty);
    expect(plan.incompleteDays, isEmpty);
    expect(plan.skippedDays, 2);

    final again = await run(entries, completeDays: true);
    expect(again.finished, isTrue);
    expect(again.entries, 0);
    expect(intakeBox.length, 3);
    expect(dayBox.get('2024-03-04')!.caloriesTracked, 1000);
  });

  test('leaves a day with entries of its own alone', () async {
    await logOwn('own', DateTime(2024, 3, 4, 13));
    final plan = await usecase.plan(entriesOf(twoDays));
    expect(plan.skippedDays, 1);
    expect(plan.newDays.keys, ['2024-03-05']);

    // Not even when incomplete days are to be completed.
    await run(entriesOf(twoDays), completeDays: true);
    expect(intakeBox.length, 2);
    expect(dayBox.get('2024-03-04'), isNull);
  });

  test('an entry logged after midnight counts for the day before', () async {
    await config.setConfigDayStartOffset(4, 0);
    await logOwn('own', DateTime(2024, 3, 5, 2));
    final plan = await usecase.plan(entriesOf(twoDays));
    expect(plan.newDays.keys, ['2024-03-05']);
    await run(entriesOf(twoDays));
    expect(dayBox.keys, ['2024-03-05']);
  });

  test('an entry logged in another time zone counts for the day it was '
      'logged on (#1309)', () async {
    // 21:00 on the 4th where it was logged, 02:00 on the 5th here.
    final here = DateTime(2024, 3, 5, 2);
    await logOwn(
      'own',
      here,
      loggedUtcOffsetMinutes: here.timeZoneOffset.inMinutes - 5 * 60,
    );
    final plan = await usecase.plan(entriesOf(twoDays));
    expect(plan.skippedDays, 1);
    expect(plan.newDays.keys, ['2024-03-05']);
  });

  test('completes a day that holds a part of the file on request', () async {
    final entries = entriesOf(twoDays);
    await run(entries);
    await intakeBox.delete(
      intakeBox.values.singleWhere((i) => i.meal.name == 'Supper').key,
    );
    dayBox.get('2024-03-04')!
      ..caloriesTracked = 300
      ..carbsTracked = 60
      ..fatTracked = 10
      ..proteinTracked = 40;

    final plan = await usecase.plan(entries);
    expect(plan.incompleteDays['2024-03-04']!.single.mealName, 'Supper');
    expect((await run(entries)).entries, 0);

    final result = await run(entries, completeDays: true);
    expect(result.entries, 1);
    expect(intakeBox.length, 3);
    expect(dayBox.get('2024-03-04')!.caloriesTracked, 1000);
    expect(dayBox.get('2024-03-04')!.proteinTracked, 80);
  });

  group('goals', () {
    test(
      'a past day gets none, today and later days get the current',
      () async {
        await run(
          entriesOf([
            mfpLine('2024-06-14', 'Lunch'),
            mfpLine('2024-06-15', 'Lunch'),
            mfpLine('2024-06-16', 'Lunch'),
          ]),
        );
        final past = dayBox.get('2024-06-14')!;
        expect(past.hasNoGoal, isTrue);
        expect(past.carbsGoal, isNull);
        expect(past.fatGoal, isNull);
        expect(past.proteinGoal, isNull);
        expect(dayBox.get('2024-06-15')!.calorieGoal, 2000);
        expect(dayBox.get('2024-06-15')!.carbsGoal, 250);
        expect(dayBox.get('2024-06-16')!.calorieGoal, 2000);
      },
    );

    // A weekday can have a calorie target of its own (#749).
    test('each new row asks for the goal of its own day', () async {
      await run(
        entriesOf([
          mfpLine('2024-06-15', 'Lunch'),
          mfpLine('2024-06-16', 'Lunch'),
        ]),
      );
      expect(kcalGoal.askedFor, [DateTime(2024, 6, 15), DateTime(2024, 6, 16)]);
    });

    // The rating of a day goes by the weight goal it was tracked under (#548).
    test('a new row for today records the weight goal, as when logging on '
        'it', () async {
      await UserDataSource(db).saveUserData(
        UserDBO.fromUserEntity(
          UserEntityFixtures.elderlyLowActiveMaleWantingToGainWeight,
        ),
      );
      await run(
        entriesOf([
          mfpLine('2024-06-14', 'Lunch'),
          mfpLine('2024-06-15', 'Lunch'),
        ]),
      );
      expect(dayBox.get('2024-06-14')!.weightGoal, isNull);
      expect(
        dayBox.get('2024-06-15')!.weightGoal,
        UserWeightGoalDBO.gainWeight,
      );
      expect(dayBox.get('2024-06-15')!.caloriesTracked, 500);
    });

    test('a new row for today has the nutrient goals of the user, one for a '
        'past day has none (#1316)', () async {
      await config.setConfigUserNutrientGoals({
        NutrientGoalKeys.fibre: 40,
        NutrientGoalKeys.magnesium: 350,
      });
      await run(
        entriesOf([
          mfpLine('2024-06-14', 'Lunch'),
          mfpLine('2024-06-15', 'Lunch'),
        ]),
      );
      expect(dayBox.get('2024-06-14')!.fibreGoal, isNull);
      expect(dayBox.get('2024-06-14')!.magnesiumGoal, isNull);
      expect(dayBox.get('2024-06-15')!.fibreGoal, 40);
      expect(dayBox.get('2024-06-15')!.magnesiumGoal, 350);
      expect(dayBox.get('2024-06-15')!.sodiumGoal, isNull);
    });

    test('a row written in another time zone is found by its key, and keeps '
        'its goal (#1309)', () async {
      await dayBox.put(
        '2024-03-04',
        TrackedDayDBO(
          // The midnight of the 4th, read in a zone further west.
          day: DateTime(2024, 3, 3, 19),
          calorieGoal: 1800,
          caloriesTracked: 0,
        ),
      );
      await run(entriesOf(twoDays));
      expect(dayBox.keys, unorderedEquals(['2024-03-04', '2024-03-05']));
      expect(dayBox.get('2024-03-04')!.calorieGoal, 1800);
      expect(dayBox.get('2024-03-04')!.caloriesTracked, 1000);
    });

    test('a day that has a row keeps its goal', () async {
      await dayBox.put(
        '2024-03-04',
        TrackedDayDBO(
          day: DateTime.utc(2024, 3, 4),
          calorieGoal: 1800,
          caloriesTracked: 0,
        ),
      );
      await run(entriesOf(twoDays));
      final row = dayBox.get('2024-03-04')!;
      expect(row.calorieGoal, 1800);
      expect(row.caloriesTracked, 1000);
    });

    test('the pass at the start of the app changes nothing', () async {
      await run(entriesOf(twoDays));
      final written = await reconcileTrackedDays(
        db,
        offsetMinutes: 0,
        currentGoals: null,
      );
      expect(written, 0);
      expect(dayBox.get('2024-03-04')!.hasNoGoal, isTrue);
      expect(dayBox.get('2024-03-04')!.caloriesTracked, 1000);
    });
  });

  group('interrupted', () {
    // 150 days: three batches.
    List<MfpMealEntry> longFile() => entriesOf([
      for (var i = 0; i < 150; i++)
        for (final meal in ['Breakfast', 'Lunch'])
          mfpLine(
            DateTime.utc(
              2023,
            ).add(Duration(days: i)).toIso8601String().substring(0, 10),
            meal,
          ),
    ]);

    void expectWhole(int days) {
      expect(intakeBox.length, days * 2);
      expect({for (final i in intakeBox.values) i.id}, hasLength(days * 2));
      expect(
        dayBox.values.where((row) => row.caloriesTracked == 1000),
        hasLength(days),
      );
      expect(
        dayBox.values.where(
          (row) => row.caloriesTracked != 0 && row.caloriesTracked != 1000,
        ),
        isEmpty,
      );
    }

    test('by a failed write, keeps whole days and can be repeated', () async {
      final entries = longFile();
      intakes.failAt = 2;
      final result = await run(entries);
      expect(result.finished, isFalse);
      expect(result.days, 60);
      expect(result.entries, 120);
      expectWhole(60);

      final plan = await usecase.plan(entries);
      expect(plan.newDays, hasLength(90));
      expect(plan.incompleteDays, isEmpty);
      final again = await run(entries);
      expect(again.finished, isTrue);
      expect(again.days, 90);
      expectWhole(150);
      expect(dayBox.values.every((row) => row.hasNoGoal), isTrue);
    });

    test('before the rows are written, writes no entries', () async {
      days.failAdding = true;
      final result = await run(entriesOf(twoDays));
      expect(result.finished, isFalse);
      expect(result.entries, 0);
      expect(intakeBox, isEmpty);
      expect(dayBox, isEmpty);
    });

    test('while adding to a day that has a row, puts the row back', () async {
      await dayBox.put(
        '2024-03-04',
        TrackedDayDBO(
          day: DateTime.utc(2024, 3, 4),
          calorieGoal: 1800,
          caloriesTracked: 0,
        ),
      );
      days.failSumming = true;
      final result = await run(entriesOf(twoDays));
      expect(result.finished, isFalse);
      expect(intakeBox, isEmpty);
      expect(dayBox.get('2024-03-04')!.calorieGoal, 1800);
      expect(dayBox.values.every((row) => row.caloriesTracked == 0), isTrue);

      expect((await run(entriesOf(twoDays))).entries, 3);
      expect(dayBox.get('2024-03-04')!.caloriesTracked, 1000);
    });

    test('by a profile switch, writes nothing more', () async {
      final result = await run(
        longFile(),
        onProgress: (done, _) {
          if (done == 60) withProfileSwitchLock(() async {});
        },
      );
      expect(result.finished, isFalse);
      expect(result.days, 60);
      expectWhole(60);
    });

    test('before it began by a profile switch, writes nothing', () async {
      final stamp = ProfileStamp.now();
      await withProfileSwitchLock(() async {});
      final result = await run(longFile(), startedOn: stamp);
      expect(result.finished, isFalse);
      expect(intakeBox, isEmpty);
      expect(dayBox, isEmpty);
    });
  });

  test('ten years of entries: progress to the end, other code runs '
      'in between', () async {
    final entries = entriesOf([
      for (var i = 0; i < 3650; i++)
        for (final meal in _meals.keys)
          mfpLine(
            DateTime.utc(
              2014,
            ).add(Duration(days: i)).toIso8601String().substring(0, 10),
            meal,
          ),
    ]);
    final progress = <double>[];
    final result = await run(
      entries,
      onProgress: (done, total) => progress.add(done / total),
    );
    expect(result.entries, 10950);
    expect(progress.length, greaterThan(50));
    expect(progress.last, 1);
    expect([...progress]..sort(), progress);
    expect(intakeBox.length, 10950);
  });

  test('imported meals are not offered as recent food', () async {
    await run(entriesOf(twoDays));
    await logOwn('own', DateTime(2024, 6, 1, 12));
    final recent = await IntakeDataSource(db).getRecentlyAddedIntake();
    expect([for (final intake in recent) intake.id], ['own']);
  });
}
