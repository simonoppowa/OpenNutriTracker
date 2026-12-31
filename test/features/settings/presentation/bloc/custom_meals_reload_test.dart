import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/merge_custom_meals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/other_profile_diaries_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/core/utils/widget/streak_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/water_widget_snapshot.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../fixture/user_entity_fixtures.dart';
import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

/// Home, the Diary and Trends live as long as the app and keep what they
/// loaded, so a delete or merge on the Custom Meals tab has to tell them to
/// read the diary again. The first three are real here: what they show is
/// under test, not only that they were told.
void main() {
  final today = DateTime(2026, 10, 5);
  var boxTag = 0;

  late Box<MealDBO> customMealBox;
  late _FlakyTrackedDays trackedDays;
  late HomeBloc home;
  late DiaryBloc diary;
  late CalendarDayBloc calendarDay;
  late _RecordingTrendsBloc trends;
  late CustomMealsBloc customMeals;

  setUpAll(registerHiveAdaptersOnce);

  MealDBO customMeal(String code, double kcal) => MealDBO(
    code: code,
    name: code,
    brands: null,
    thumbnailImageUrl: null,
    mainImageUrl: null,
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: 100,
    servingUnit: 'g',
    servingSize: '',
    source: MealSourceDBO.custom,
    nutriments: MealNutrimentsDBO(
      energyKcal100: kcal,
      carbohydrates100: kcal / 10,
      fat100: kcal / 50,
      proteins100: kcal / 20,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
  );

  /// Today holds oats twice at breakfast, 200 of 2000 kcal, and Home and the
  /// Diary have loaded it.
  setUp(() async {
    DayBoundaryCalc.clock = () => today.add(const Duration(hours: 13));
    final tag = boxTag++;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('custom_reload_${name}_$tag', bytes: Uint8List(0));
    customMealBox = await open<MealDBO>('meals');
    final intakeBox = await open<IntakeDBO>('intake');
    final trackedDayBox = await open<TrackedDayDBO>('day');
    final profileBox = await open<ProfileDBO>('profiles');
    await profileBox.add(
      ProfileDBO(id: 'me', name: 'Me', createdAt: today, boxSuffix: ''),
    );
    final db = FakeHiveDBProvider(
      activeProfileId: 'me',
      configBox: await open<ConfigDBO>('config'),
      intakeBox: intakeBox,
      trackedDayBox: trackedDayBox,
      userActivityBox: await open<UserActivityDBO>('activity'),
      customMealBox: customMealBox,
      profileBox: profileBox,
    );
    final configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();

    final oats = customMeal('oats', 100);
    await customMealBox.addAll([oats, customMeal('rice', 130)]);
    await intakeBox.addAll([
      for (final id in ['o1', 'o2'])
        IntakeDBO(
          id: id,
          unit: 'g',
          amount: 100,
          type: IntakeTypeDBO.breakfast,
          meal: oats,
          dateTime: today.add(const Duration(hours: 9)),
        ),
    ]);
    final trackedDayRepository = TrackedDayRepository(TrackedDayDataSource(db));
    trackedDays = _FlakyTrackedDays(trackedDayRepository);
    await trackedDays.addNewTrackedDay(today, 2000, 250, 70, 100);
    await trackedDays.addDayCaloriesTracked(today, 200);
    await trackedDays.addDayMacrosTracked(
      today,
      carbsTracked: 20,
      fatTracked: 4,
      proteinTracked: 10,
    );

    final configRepository = ConfigRepository(configDataSource);
    final getConfig = GetConfigUsecase(configRepository);
    final addConfig = AddConfigUsecase(configRepository);
    final intakeRepository = IntakeRepository(IntakeDataSource(db));
    final getIntake = GetIntakeUsecase(
      intakeRepository,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    final deleteIntake = DeleteIntakeUsecase(intakeRepository);
    final updateIntake = UpdateIntakeUsecase(intakeRepository);
    final getTrackedDay = GetTrackedDayUsecase(trackedDayRepository);
    final favourites = _NoFavourites();
    final otherProfiles = OtherProfileDiariesUsecase(db);

    home = HomeBloc(
      getConfig,
      addConfig,
      getIntake,
      deleteIntake,
      updateIntake,
      _NoActivities(),
      _UnusedDeleteUserActivity(),
      trackedDays,
      _KcalGoal(),
      _MacroGoal(),
      _UnusedUpdateUserActivity(),
      _User(),
      _NoWater(),
      _UnusedAddWaterIntake(),
      _UnusedDeleteWaterIntake(),
      calorieWidgetStore: _NoWidget(),
    );
    diary = DiaryBloc(getTrackedDay, getConfig, getIntake);
    calendarDay = CalendarDayBloc(
      _NoActivities(),
      getIntake,
      deleteIntake,
      _UnusedDeleteUserActivity(),
      getTrackedDay,
      trackedDays,
      updateIntake,
      _UnusedUpdateUserActivity(),
      getConfig,
      addConfig,
    );
    trends = _RecordingTrendsBloc();
    locator
      ..registerSingleton<HomeBloc>(home)
      ..registerSingleton<DiaryBloc>(diary)
      ..registerSingleton<CalendarDayBloc>(calendarDay)
      ..registerSingleton<TrendsBloc>(trends);
    customMeals = CustomMealsBloc(
      CustomMealDataSource(db),
      getIntake,
      deleteIntake,
      trackedDays,
      MergeCustomMealsUseCase(
        CustomMealDataSource(db),
        intakeRepository,
        trackedDays,
        favourites,
        otherProfiles,
      ),
      favourites,
      otherProfiles,
    );

    home.add(const LoadItemsEvent());
    diary.add(const LoadDiaryYearEvent());
    calendarDay.add(LoadCalendarDayEvent(today));
    await pumpEventQueue();
  });

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await customMeals.close();
    await home.close();
    await diary.close();
    await calendarDay.close();
    await locator.reset();
  });

  List<String> read(List<IntakeEntity> entries) => [
    for (final entry in entries) '${entry.id} ${entry.meal.code}',
  ];

  /// Expects the open screens to show [entries], in whichever order Home and
  /// the day list them, with [kcal] on Home and [trackedKcal] on the Diary.
  void expectShown(
    List<String> entries, {
    required double kcal,
    double? trackedKcal,
  }) {
    final homeState = home.state as HomeLoadedState;
    expect(read(homeState.breakfastIntakeList), unorderedEquals(entries));
    expect(homeState.totalKcalSupplied, closeTo(kcal, 1e-9));
    expect(homeState.totalKcalLeft, closeTo(2000 - kcal, 1e-9));

    final dayState = calendarDay.state as CalendarDayLoaded;
    expect(read(dayState.breakfastIntakeList), unorderedEquals(entries));
    expect(
      dayState.trackedDayEntity!.caloriesTracked,
      closeTo(trackedKcal ?? kcal, 1e-9),
    );

    final diaryState = diary.state as DiaryLoadedState;
    expect(
      diaryState.trackedDayMap.values.single.caloriesTracked,
      closeTo(trackedKcal ?? kcal, 1e-9),
    );
    expect(diaryState.daysWithEntries, hasLength(entries.isEmpty ? 0 : 1));
  }

  test('Home and the Diary drop the entries of a deleted meal', () async {
    expectShown(['o1 oats', 'o2 oats'], kcal: 200);

    customMeals.add(DeleteCustomMealEvent('oats'));
    await pumpEventQueue();

    expect(customMeals.state, isA<CustomMealsLoadedState>());
    expect(customMealBox.values.map((meal) => meal.code), ['rice']);
    expectShown([], kcal: 0);
    expect(trends.events, [isA<RefreshTrendsEvent>()]);
  });

  test('Home and the Diary show the survivor of a merge', () async {
    expectShown(['o1 oats', 'o2 oats'], kcal: 200);

    customMeals.add(MergeCustomMealsEvent(loserKey: 'oats', winnerKey: 'rice'));
    await pumpEventQueue();

    expect(customMeals.state, isA<CustomMealsMergedState>());
    expectShown(['o1 rice', 'o2 rice'], kcal: 260);
    expect(trends.events, [isA<RefreshTrendsEvent>()]);
  });

  // The entries written before the failure stay written, so the open screens
  // are as stale as after a success. The day's total follows on the retry.
  test('Home and the Diary show what a delete that failed part-way '
      'changed', () async {
    trackedDays.failNext = true;
    customMeals.add(DeleteCustomMealEvent('oats'));
    await pumpEventQueue();

    expect(customMeals.state, isA<CustomMealsChangeFailedState>());
    expectShown(['o2 oats'], kcal: 100, trackedKcal: 200);
    expect(trends.events, [isA<RefreshTrendsEvent>()]);

    customMeals.add(DeleteCustomMealEvent('oats'));
    await pumpEventQueue();

    expect(customMeals.state, isNot(isA<CustomMealsChangeFailedState>()));
    expectShown([], kcal: 0);
  });

  test('Home and the Diary show what a merge that failed part-way '
      'changed', () async {
    trackedDays.failNext = true;
    final merge = MergeCustomMealsEvent(loserKey: 'oats', winnerKey: 'rice');
    customMeals.add(merge);
    await pumpEventQueue();

    expect(customMeals.state, isA<CustomMealsChangeFailedState>());
    expectShown(['o1 rice', 'o2 rice'], kcal: 260, trackedKcal: 200);
    expect(trends.events, [isA<RefreshTrendsEvent>()]);

    customMeals.add(merge);
    await pumpEventQueue();

    expect(customMeals.state, isA<CustomMealsMergedState>());
    expectShown(['o1 rice', 'o2 rice'], kcal: 260);
  });
}

/// The day totals; one write can be made to fail after its entry was
/// written.
class _FlakyTrackedDays extends AddTrackedDayUsecase {
  _FlakyTrackedDays(super.trackedDayRepository);

  bool failNext = false;

  void _failIfAsked() {
    if (!failNext) return;
    failNext = false;
    throw StateError('cannot write the tracked day');
  }

  @override
  Future<void> addDayCaloriesTracked(DateTime day, double caloriesTracked) {
    _failIfAsked();
    return super.addDayCaloriesTracked(day, caloriesTracked);
  }

  @override
  Future<void> removeDayCaloriesTracked(DateTime day, double caloriesTracked) {
    _failIfAsked();
    return super.removeDayCaloriesTracked(day, caloriesTracked);
  }
}

class _RecordingTrendsBloc extends Fake implements TrendsBloc {
  final events = <TrendsEvent>[];

  @override
  void add(TrendsEvent event) => events.add(event);
}

/// No meal here is starred.
class _NoFavourites extends Fake implements FavouriteMealRepository {
  @override
  Future<void> keepLatestCustomMealSnapshot(String mealKey) async {}

  @override
  Future<void> mergeCustomMealFavourite(
    String loserKey,
    MealDBO winner,
  ) async {}
}

class _NoActivities extends Fake implements GetUserActivityUsecase {
  @override
  Future<List<UserActivityEntity>> getTodayUserActivity({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];

  @override
  Future<List<UserActivityEntity>> getUserActivityByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getTodayEntries({
    required int dayStartOffsetTotalMinutes,
  }) async => [];
}

class _User extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async => 2000;
}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 0;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 0;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 0;
}

class _NoWidget implements CalorieWidgetStore {
  @override
  int get generation => 0;

  @override
  Future<void> write(
    CalorieWidgetSnapshot snapshot,
    CalorieWidgetLabels labels, {
    int? generation,
  }) async {}

  @override
  Future<void> writeStreak(
    StreakWidgetSnapshot streak,
    S s, {
    int? generation,
  }) async {}

  @override
  Future<void> writeWater(
    WaterWidgetSnapshot water,
    S s, {
    int? generation,
  }) async {}

  @override
  Future<void> clear() async {}

  @override
  Future<void> relabel(S s) async {}
}

class _UnusedDeleteUserActivity extends Fake
    implements DeleteUserActivityUsecase {}

class _UnusedUpdateUserActivity extends Fake
    implements UpdateUserActivityUsecase {}

class _UnusedAddWaterIntake extends Fake implements AddWaterIntakeUsecase {}

class _UnusedDeleteWaterIntake extends Fake
    implements DeleteWaterIntakeUsecase {}
