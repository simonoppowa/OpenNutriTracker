import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/move_intake_totals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';

import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

class _FakeUpdateActivity extends Fake implements UpdateUserActivityUsecase {}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async => 2100;
}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 260;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 70;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 105;
}

/// 40 g of a 500 kcal-per-100 g chocolate bar.
IntakeEntity _bar(DateTime dateTime) => IntakeEntity(
  id: 'bar',
  unit: 'g',
  amount: 40,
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

/// Editing an entry in the Diary can change the day it was eaten on. The
/// Diary lists by the entry's date, so the entry moves at once; the day
/// totals are kept apart and have to be moved with it.
void main() {
  var boxTag = 0;

  late Box<TrackedDayDBO> trackedDayBox;
  late Box<IntakeDBO> intakeBox;
  late IntakeRepository intakeRepository;
  late ConfigDataSource configDataSource;
  late CalendarDayBloc bloc;

  // The day the Diary has open, as its calendar hands it over.
  final the13th = DateTime.utc(2026, 12, 13);

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    final tag = boxTag++;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('calendar_move_${name}_$tag', bytes: Uint8List(0));
    trackedDayBox = await open<TrackedDayDBO>('day');
    intakeBox = await open<IntakeDBO>('intake');
    final db = FakeHiveDBProvider(
      configBox: await open<ConfigDBO>('config'),
      intakeBox: intakeBox,
      trackedDayBox: trackedDayBox,
      userActivityBox: await open<UserActivityDBO>('act'),
    );
    configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();

    intakeRepository = IntakeRepository(IntakeDataSource(db));
    final activityRepository = UserActivityRepository(
      UserActivityDataSource(db),
    );
    final configRepository = ConfigRepository(configDataSource);
    final trackedDayRepository = TrackedDayRepository(TrackedDayDataSource(db));
    final addTrackedDay = AddTrackedDayUsecase(trackedDayRepository);
    final getConfig = GetConfigUsecase(configRepository);

    await trackedDayBox.put(
      '2026-12-13',
      _row(DateTime(2026, 12, 13), kcal: 200),
    );

    bloc = CalendarDayBloc(
      GetUserActivityUsecase(activityRepository),
      GetIntakeUsecase(
        intakeRepository,
        RecipeRepository(RecipeDataSource(db)),
        HiddenRecentDataSource(db),
      ),
      DeleteIntakeUsecase(intakeRepository),
      DeleteUserActivityUsecase(activityRepository, configRepository),
      GetTrackedDayUsecase(trackedDayRepository),
      addTrackedDay,
      UpdateIntakeUsecase(intakeRepository),
      _FakeUpdateActivity(),
      getConfig,
      AddConfigUsecase(configRepository),
      moveIntakeTotals: MoveIntakeTotalsUsecase(
        addTrackedDay,
        getConfig,
        _KcalGoal(),
        _MacroGoal(),
      ),
    );
  });

  tearDown(() => bloc.close());

  IntakeEntity entry() => IntakeEntity.fromIntakeDBO(intakeBox.values.single);

  Future<List<String>> listedOn(DateTime day) async {
    bloc.add(LoadCalendarDayEvent(day));
    final loaded =
        await bloc.stream.firstWhere((s) => s is CalendarDayLoaded)
            as CalendarDayLoaded;
    return loaded.snackIntakeList.map((intake) => intake.id).toList();
  }

  test('a new date moves the entry to a day that has a row', () async {
    await intakeRepository.addIntake(_bar(DateTime(2026, 12, 13, 1)));
    await trackedDayBox.put(
      '2026-12-12',
      _row(DateTime(2026, 12, 12), kcal: 1500),
    );
    final eaten = DateTime(2026, 12, 12, 20);

    final (:stored, :movedTo) = await bloc.updateIntakeItem('bar', {
      'amount': 40.0,
      'dateTime': eaten,
    }, the13th);

    expect(stored, isTrue);
    expect(movedTo, DateTime(2026, 12, 12));
    expect(entry().dateTime, eaten);
    expect(trackedDayBox.get('2026-12-13')!.caloriesTracked, closeTo(0, 1e-9));
    expect(
      trackedDayBox.get('2026-12-12')!.caloriesTracked,
      closeTo(1700, 1e-9),
    );
    expect(await listedOn(the13th), isEmpty);
    expect(await listedOn(DateTime.utc(2026, 12, 12)), ['bar']);
  });

  test('a day that was never tracked gets a row with goals', () async {
    await intakeRepository.addIntake(_bar(DateTime(2026, 12, 13, 1)));

    final (:stored, :movedTo) = await bloc.updateIntakeItem('bar', {
      'amount': 40.0,
      'dateTime': DateTime(2026, 12, 10, 20),
    }, the13th);

    expect(stored, isTrue);
    expect(movedTo, DateTime(2026, 12, 10));
    final the10th = trackedDayBox.get('2026-12-10')!;
    expect(the10th.caloriesTracked, closeTo(200, 1e-9));
    expect(the10th.calorieGoal, 2100);
    expect(the10th.proteinGoal, 105);
    expect(trackedDayBox.get('2026-12-13')!.caloriesTracked, closeTo(0, 1e-9));
  });

  test('an entry added from the Diary can be given a time of day', () async {
    // Adding from the Diary stores the bare date; a time on that date
    // keeps the entry on its day and moves nothing.
    await intakeRepository.addIntake(_bar(the13th));
    final withTime = DateTime(2026, 12, 13, 20);

    final (:stored, :movedTo) = await bloc.updateIntakeItem('bar', {
      'amount': 40.0,
      'dateTime': withTime,
    }, the13th);

    expect(stored, isTrue);
    expect(movedTo, isNull);
    expect(entry().dateTime, withTime);
    expect(trackedDayBox.get('2026-12-13')!.caloriesTracked, 200);
    expect(await listedOn(the13th), ['bar']);
  });

  test(
    'under a day boundary a time before it moves the entry back a day',
    () async {
      await configDataSource.setConfigDayStartOffset(4, 0);
      await intakeRepository.addIntake(_bar(DateTime(2026, 12, 13, 12)));
      await trackedDayBox.put(
        '2026-12-12',
        _row(DateTime(2026, 12, 12), kcal: 1500),
      );
      // 01:30 on the 13th is still the diary's 12th.
      final smallHours = DateTime(2026, 12, 13, 1, 30);

      final (:stored, :movedTo) = await bloc.updateIntakeItem('bar', {
        'amount': 40.0,
        'dateTime': smallHours,
      }, the13th);

      expect(stored, isTrue);
      expect(movedTo, DateTime(2026, 12, 12));
      expect(
        trackedDayBox.get('2026-12-13')!.caloriesTracked,
        closeTo(0, 1e-9),
      );
      expect(
        trackedDayBox.get('2026-12-12')!.caloriesTracked,
        closeTo(1700, 1e-9),
      );
      expect(await listedOn(the13th), isEmpty);
      expect(await listedOn(DateTime.utc(2026, 12, 12)), ['bar']);
    },
  );
}
