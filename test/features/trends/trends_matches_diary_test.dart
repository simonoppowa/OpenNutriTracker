import 'dart:async';
import 'dart:typed_data';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/water_intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_logged_days_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/move_intake_totals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/set_day_boundary_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_time.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/weight_trend_chart.dart';
import 'package:opennutritracker/features/trends/domain/usecase/get_nutrient_days_usecase.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/trends_range_pills.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/physical_activity_entity_fixtures.dart';
import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/dst.dart';
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/trends_tiles.dart';

/// #628: food and water logged after midnight, but before "Day starts at",
/// showed on the next day in Trends while the Diary had them on the day
/// before.
///
/// These tests log through the app's own writers into real boxes, then compare
/// the Trends overview and the page of each metric with what the Diary loads
/// for each day: calories, carbs and water per day, the daily averages, the
/// mean calorie goal, the period's calories and the current streak. They cover the whole way, from the write to the chart: each
/// piece has tests of its own, but #628 was two pieces that disagreed.

class _Goals extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async => 2000;
}

class _MacroGoals extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 200;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 60;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 90;
}

class _User extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _NoUserRepository extends Fake implements UserRepository {}

class _NoProducts extends Fake implements ProductsRepository {}

class _NoRemoteCache extends Fake implements RemoteSearchCacheDataSource {}

class _NoUpdateActivity extends Fake implements UpdateUserActivityUsecase {}

class _IdleHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _IdleDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

/// 200 kcal, 40 g carbs, 2 g fat and 6 g protein per 100 g.
final _toast = MealEntity(
  code: null,
  name: 'Toast',
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: 100,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: 200,
    carbohydrates100: 40,
    fat100: 2,
    proteins100: 6,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

/// What one day shows, in the Diary or in Trends.
typedef _Day = ({double kcal, double carbs, int waterMl});

const _nothing = (kcal: 0.0, carbs: 0.0, waterMl: 0);

void main() {
  var boxTag = 0;
  var logged = 0;

  late FakeHiveDBProvider db;
  late ConfigDataSource config;
  late CalendarDayBloc diary;
  late TrendsBloc trends;
  late MealDetailBloc mealDetail;
  late GetWaterIntakeUsecase getWater;
  late AddWaterIntakeUsecase addWater;
  late AddWeightLogUsecase addWeight;
  late LogUserActivityUsecase logActivity;

  void setClock(DateTime now) {
    DayBoundaryCalc.clock = () => now;
    WeightTrendChart.clock = () => now;
  }

  setUpAll(registerHiveAdaptersOnce);

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    WeightTrendChart.clock = DateTime.now;
    await locator.reset();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> moveDayStart(int hours, [int minutes = 0]) =>
      SetDayBoundaryUsecase(db, config).setDayBoundary(hours, minutes);

  /// The Trends page on top of empty boxes, with the day starting at
  /// [dayStartHours].
  Future<void> pumpApp(WidgetTester tester, {int dayStartHours = 0}) async {
    final tag = boxTag++;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('trends_diary_${name}_$tag', bytes: Uint8List(0));
    db = FakeHiveDBProvider(
      configBox: await open<ConfigDBO>('config'),
      intakeBox: await open<IntakeDBO>('intake'),
      trackedDayBox: await open<TrackedDayDBO>('day'),
      userActivityBox: await open<UserActivityDBO>('activity'),
      waterIntakeBox: await open<WaterIntakeDBO>('water'),
      weightLogBox: await open<WeightLogDBO>('weight'),
    );
    config = ConfigDataSource(db);
    await config.initializeConfig();
    await moveDayStart(dayStartHours);

    final configRepository = ConfigRepository(config);
    final intakes = IntakeRepository(IntakeDataSource(db));
    final activities = UserActivityRepository(UserActivityDataSource(db));
    final trackedDays = TrackedDayRepository(TrackedDayDataSource(db));
    final water = WaterIntakeRepository(WaterIntakeDataSource(db));
    final weights = WeightLogRepository(WeightLogDataSource(db));
    final getConfig = GetConfigUsecase(configRepository);
    final getTrackedDay = GetTrackedDayUsecase(trackedDays);
    final addTrackedDay = AddTrackedDayUsecase(trackedDays);
    final addIntake = AddIntakeUsecase(intakes);
    getWater = GetWaterIntakeUsecase(water);
    addWater = AddWaterIntakeUsecase(water);
    addWeight = AddWeightLogUsecase(weights, _NoUserRepository());
    logActivity = LogUserActivityUsecase(
      AddUserActivityUsecase(activities),
      addTrackedDay,
      _Goals(),
      _MacroGoals(),
    );
    mealDetail = MealDetailBloc(
      addIntake,
      addTrackedDay,
      _Goals(),
      _MacroGoals(),
      getTrackedDay,
      _NoProducts(),
      _NoRemoteCache(),
    );
    diary = CalendarDayBloc(
      GetUserActivityUsecase(activities),
      GetIntakeUsecase(
        intakes,
        RecipeRepository(RecipeDataSource(db)),
        HiddenRecentDataSource(db),
      ),
      DeleteIntakeUsecase(intakes),
      DeleteUserActivityUsecase(activities, configRepository),
      getTrackedDay,
      addTrackedDay,
      UpdateIntakeUsecase(intakes),
      _NoUpdateActivity(),
      getConfig,
      AddConfigUsecase(configRepository),
      moveIntakeTotals: MoveIntakeTotalsUsecase(
        addTrackedDay,
        getConfig,
        _Goals(),
        _MacroGoals(),
      ),
    );
    trends = TrendsBloc(
      getTrackedDay,
      GetWeightLogUsecase(weights),
      _User(),
      getConfig,
      getWater,
      getNutrientDaysUsecase: GetNutrientDaysUsecase(intakes),
      getLoggedDaysUsecase: GetLoggedDaysUsecase(intakes),
    );
    locator
      ..registerSingleton<CalendarDayBloc>(diary)
      ..registerSingleton<TrendsBloc>(trends)
      ..registerSingleton<DiaryBloc>(_IdleDiaryBloc())
      ..registerSingleton<HomeBloc>(_IdleHomeBloc())
      ..registerSingleton<AddIntakeUsecase>(addIntake)
      ..registerSingleton<AddTrackedDayUsecase>(addTrackedDay)
      ..registerSingleton<GetTrackedDayUsecase>(getTrackedDay)
      ..registerSingleton<GetKcalGoalUsecase>(_Goals())
      ..registerSingleton<GetMacroGoalUsecase>(_MacroGoals());

    // The Trends list is lazy; a tall surface builds every tile.
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          initialRoute: NavigationOptions.mainRoute,
          routes: {
            NavigationOptions.mainRoute: (_) =>
                const Scaffold(body: TrendsPage()),
          },
        ),
      ),
    );
    await settle(tester);
  }

  /// Logs [kcal] of toast. [at] is the clock, as Home passes it, or the
  /// midnight label of a day picked in the Diary.
  Future<void> logFood(WidgetTester tester, DateTime at, double kcal) =>
      mealDetail.addIntake(
        tester.element(find.byType(TrendsPage)),
        'g',
        '${kcal / 2}',
        IntakeTypeEntity.snack,
        _toast,
        at,
      );

  /// Logs [kcal] and a tenth as many grams of carbs with the Quick Add sheet.
  /// [eatenAt] is a time picked on the add-food screen, in place of [at].
  Future<void> quickAdd(
    WidgetTester tester,
    DateTime at,
    int kcal, {
    LogTime? eatenAt,
  }) async {
    unawaited(
      showQuickAddBottomSheet(
        tester.element(find.byType(TrendsPage)),
        intakeType: IntakeTypeEntity.dinner,
        day: at,
        logTime: eatenAt,
      ),
    );
    await tester.pumpAndSettle();
    Finder field(String name) => find.descendant(
      of: find.bySemanticsIdentifier('quick-add-$name'),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field('title'), 'Night snack');
    await tester.enterText(field('energy'), '$kcal');
    await tester.enterText(field('carbs'), '${kcal ~/ 10}');
    await tester.enterText(field('fat'), '1');
    await tester.enterText(field('protein'), '1');
    await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
    await tester.pumpAndSettle();
    expect(find.byType(QuickAddBottomSheet), findsNothing);
  }

  Future<void> drink(DateTime at, int ml) => addWater.addEntry(
    WaterIntakeEntity(id: 'water-${logged++}', dateTime: at, amountMl: ml),
  );

  Future<void> burn(DateTime at, double kcal) => logActivity.logActivity(
    UserActivityEntity(
      'activity-${logged++}',
      30,
      kcal,
      at,
      PhysicalActivityFixtures.moderateBicycling,
    ),
    day: at,
  );

  /// The Diary's figures for [day], added up from the entries it lists. The
  /// row its summary card shows has to agree with them.
  Future<
    ({_Day figures, double fat, double protein, double? goal, bool onTrack})
  >
  diaryDay(WidgetTester tester, DateTime day) async {
    final loaded = diary.stream.firstWhere((s) => s is CalendarDayLoaded);
    diary.add(LoadCalendarDayEvent(day));
    final shown = await loaded as CalendarDayLoaded;
    final entries = [
      ...shown.breakfastIntakeList,
      ...shown.lunchIntakeList,
      ...shown.dinnerIntakeList,
      ...shown.snackIntakeList,
    ];
    final kcal = entries.fold(0.0, (sum, e) => sum + e.totalKcal);
    final carbs = entries.fold(0.0, (sum, e) => sum + e.totalCarbsGram);
    final fat = entries.fold(0.0, (sum, e) => sum + e.totalFatsGram);
    final protein = entries.fold(0.0, (sum, e) => sum + e.totalProteinsGram);
    final row = shown.trackedDayEntity;
    expect(row?.caloriesTracked ?? 0, closeTo(kcal, 1e-6), reason: '$day');
    expect(row?.carbsTracked ?? 0, closeTo(carbs, 1e-6), reason: '$day');
    final burned = shown.userActivityList.fold(
      0.0,
      (sum, activity) => sum + activity.burnedKcal,
    );
    if (row != null) {
      expect(row.calorieGoal, closeTo(2000 + burned, 1e-6), reason: '$day');
    }
    // Home shows the water, by the same day the Diary has.
    final water = await getWater.getEntriesForDay(
      day,
      dayStartOffsetTotalMinutes: (await GetConfigUsecase(
        ConfigRepository(config),
      ).getConfig()).dayStartOffsetTotalMinutes,
    );
    return (
      figures: (
        kcal: kcal,
        carbs: carbs,
        waterMl: water.fold(0, (sum, e) => sum + e.amountMl),
      ),
      fat: fat,
      protein: protein,
      goal: row?.calorieGoal,
      onTrack: row?.isOnTrack ?? false,
    );
  }

  LineChartData chart(WidgetTester tester, String label) => tester
      .widget<LineChart>(
        find.descendant(
          of: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == label,
          ),
          matching: find.byType(LineChart),
        ),
      )
      .data;

  /// The y of every day on the chart [label]; a gap counts as 0.
  List<double> plotted(WidgetTester tester, String label) => [
    for (final spot in chart(tester, label).lineBarsData.first.spots)
      spot.y.isNaN ? 0 : spot.y,
  ];

  /// What the card that says [text] says at [matching].
  Finder onCardOf(String text, Finder matching) => find.descendant(
    of: find.ancestor(of: find.text(text), matching: find.byType(AppCard)),
    matching: matching,
  );

  Finder onTile(String metric, Pattern text) => find.descendant(
    of: trendsTile(metric),
    matching: find.textContaining(text),
  );

  /// Reloads Trends, checks its tiles and pages against the Diary, and returns
  /// what both show for the days with anything on them, by day of the month.
  Future<Map<int, _Day>> readTrends(
    WidgetTester tester, {
    int rangeDays = 7,
  }) async {
    trends.add(LoadTrendsEvent(rangeDays: rangeDays));
    await settle(tester);
    final state = trends.state as TrendsLoaded;
    final window = CalendarDayCalc.daysEnding(
      state.logicalToday,
      state.windowDays,
    );
    final inDiary = [for (final day in window) await diaryDay(tester, day)];
    final s = S.of(tester.element(find.byType(TrendsPage)));
    double sumOf(Iterable<double> values) => values.fold(0, (a, b) => a + b);
    double average(Iterable<double> values) => sumOf(values) / window.length;

    final kcalSum = sumOf(inDiary.map((day) => day.figures.kcal));
    final waterSum = inDiary.fold(0, (sum, day) => sum + day.figures.waterMl);
    final macros = [
      average(inDiary.map((day) => day.figures.carbs)).round(),
      average(inDiary.map((day) => day.fat)).round(),
      average(inDiary.map((day) => day.protein)).round(),
    ];
    // Activities raise a day's goal; a day without a row has none.
    final goals = inDiary.map((day) => day.goal).nonNulls;
    final meanGoal = goals.isEmpty
        ? null
        : (sumOf(goals) / goals.length).round();
    final eaten = inDiary.where((day) => day.figures.kcal > 0);

    // The streak: the Diary's on-track days up to today, which may be open.
    final rated = [for (final day in inDiary) day.onTrack];
    if (!rated.last) rated.removeLast();
    final streak = rated.reversed.takeWhile((onTrack) => onTrack).length;
    expect(
      tester
          .widget<Text>(
            onCardOf(s.trendsDayStreakLabel, find.byType(Text)).first,
          )
          .data,
      '$streak',
    );

    // The tiles' averages over the window.
    final kcalAverage = (kcalSum / window.length).round();
    expect(
      onTile(
        'calories',
        RegExp('^$kcalAverage ${meanGoal == null ? '' : '/ $meanGoal '}kcal\$'),
      ),
      findsOneWidget,
    );
    expect(
      [
        for (final text in tester.widgetList<Text>(
          onTile('macros', RegExp(r'^\d+ g$')),
        ))
          text.data,
      ],
      [for (final grams in macros) '$grams g'],
    );
    expect(
      onTile(
        'water',
        s.waterChipLabel((waterSum / window.length).round(), state.waterGoalMl),
      ),
      findsOneWidget,
    );
    // This one is over the days with a value, which it counts.
    expect(
      onTile(
        'nutrients',
        eaten.isEmpty
            ? s.trendsPeriodNothingLogged
            : s.trendsPeriodBasedOnDays(eaten.length),
      ),
      findsOneWidget,
    );

    await openTrendsTile(tester, 'calories');
    final kcal = kcalSum == 0
        ? List.filled(window.length, 0.0)
        : plotted(tester, s.trendsCaloriesLabel);
    if (kcalSum == 0) {
      expect(find.text(s.trendsNoCaloriesInRange), findsOneWidget);
    } else {
      // The dashed line is the mean goal.
      expect(
        chart(
          tester,
          s.trendsCaloriesLabel,
        ).extraLinesData.horizontalLines.map((line) => line.y.round()),
        [meanGoal],
      );
    }
    // The period's totals (#1507): the days with food only.
    if (eaten.isEmpty) {
      expect(
        onCardOf(
          s.trendsPeriodBalanceLabel,
          find.text(s.trendsPeriodNothingLogged),
        ),
        findsOneWidget,
      );
    } else {
      String figure(double value) => value.round().toString().replaceAllMapped(
        RegExp(r'(?<=\d)(?=(\d{3})+$)'),
        (_) => ',',
      );
      final goal = sumOf(eaten.map((day) => day.goal!));
      expect(
        onCardOf(
          s.trendsPeriodBalanceLabel,
          find.textContaining('${figure(kcalSum)} / ${figure(goal)} kcal'),
        ),
        findsOneWidget,
      );
      expect(
        onCardOf(
          s.trendsPeriodBalanceLabel,
          find.text(s.trendsPeriodDaysCounted(eaten.length, window.length)),
        ),
        findsOneWidget,
      );
    }
    await closeTrendsPage(tester);

    await openTrendsTile(tester, 'macros');
    expect([
      for (final text in tester.widgetList<Text>(
        find.textContaining(RegExp(r'^\d+ / \d+ g$')),
      ))
        int.parse(text.data!.split(' / ').first),
    ], macros);
    await closeTrendsPage(tester);

    await openTrendsTile(tester, 'nutrients');
    final carbs = eaten.isEmpty
        ? List.filled(window.length, 0.0)
        : plotted(tester, s.carbsLabel);
    await closeTrendsPage(tester);

    await openTrendsTile(tester, 'water');
    final water = waterSum == 0
        ? List.filled(window.length, 0.0)
        : plotted(tester, s.trendsWaterLabel);
    if (waterSum == 0) {
      expect(find.text(s.trendsNoWaterInRange), findsOneWidget);
    }
    await closeTrendsPage(tester);

    final inTrends = [
      for (final i in List.generate(window.length, (i) => i))
        (kcal: kcal[i], carbs: carbs[i], waterMl: water[i].round()),
    ];
    expect(inTrends, [for (final day in inDiary) day.figures]);
    return {
      for (final (i, day) in window.indexed)
        if (inTrends[i] != _nothing) day.day: inTrends[i],
    };
  }

  /// The evening of the 14th and the night after it: 22:00 before midnight,
  /// 02:00 and 05:00 after it, 08:30 once every day start has passed. Each
  /// amount is twice the one before, so a sum names its entries.
  Future<void> logNight(WidgetTester tester, {required DateTime until}) async {
    for (final (at, log) in <(DateTime, Future<void> Function(DateTime))>[
      (
        DateTime(2026, 9, 14, 22, 0, 5),
        (at) async {
          await logFood(tester, at, 100);
          await drink(at, 100);
          await burn(at, 50);
        },
      ),
      (
        DateTime(2026, 9, 15, 2, 0, 5),
        (at) async {
          await quickAdd(tester, at, 200);
          await drink(at, 200);
          await burn(at, 300);
        },
      ),
      (
        DateTime(2026, 9, 15, 5, 0, 5),
        (at) async {
          await logFood(tester, at, 400);
          await drink(at, 400);
        },
      ),
      (
        DateTime(2026, 9, 15, 8, 30, 5),
        (at) async {
          await logFood(tester, at, 800);
          await drink(at, 800);
          await burn(at, 100);
        },
      ),
    ]) {
      if (at.isAfter(until)) return;
      setClock(at);
      await log(at);
    }
  }

  // Toast has a fifth of its kcal in carbs, Quick Add a tenth.
  const evening = (kcal: 100.0, carbs: 20.0, waterMl: 100);
  const eveningAndTwo = (kcal: 300.0, carbs: 40.0, waterMl: 300);
  const beforeEight = (kcal: 700.0, carbs: 120.0, waterMl: 700);
  const fromMidnight = (kcal: 1400.0, carbs: 260.0, waterMl: 1400);
  const fromFour = (kcal: 1200.0, carbs: 240.0, waterMl: 1200);
  const fromEight = (kcal: 800.0, carbs: 160.0, waterMl: 800);

  group('food, quick add, water and activities around midnight, read', () {
    for (final (dayStart, atThree, atSix, atNine) in [
      (
        0,
        {14: evening, 15: (kcal: 200.0, carbs: 20.0, waterMl: 200)},
        {14: evening, 15: (kcal: 600.0, carbs: 100.0, waterMl: 600)},
        {14: evening, 15: fromMidnight},
      ),
      (
        4,
        {14: eveningAndTwo},
        {14: eveningAndTwo, 15: (kcal: 400.0, carbs: 80.0, waterMl: 400)},
        {14: eveningAndTwo, 15: fromFour},
      ),
      (
        8,
        {14: eveningAndTwo},
        {14: beforeEight},
        {14: beforeEight, 15: fromEight},
      ),
    ]) {
      for (final (hour, expected) in [(3, atThree), (6, atSix), (9, atNine)]) {
        testWidgets('at 0$hour:00 with a 0$dayStart:00 day start', (
          tester,
        ) async {
          final now = DateTime(2026, 9, 15, hour);
          setClock(DateTime(2026, 9, 14, 21));
          await pumpApp(tester, dayStartHours: dayStart);
          await logNight(tester, until: now);
          setClock(now);

          expect(await readTrends(tester), expected);
          // "All" starts at the first entry; it has the same days.
          expect(await readTrends(tester, rangeDays: 0), expected);
        });
      }
    }
  });

  testWidgets('Quick Add over Trends shows on the right day by itself', (
    tester,
  ) async {
    final now = DateTime(2026, 9, 15, 2, 0, 5);
    setClock(now);
    await pumpApp(tester, dayStartHours: 8);
    await quickAdd(tester, now, 200);
    await settle(tester);

    // The last day of the window is the 14th, not an empty 15th.
    final s = S.of(tester.element(find.byType(TrendsPage)));
    await openTrendsTile(tester, 'calories');
    expect(plotted(tester, s.trendsCaloriesLabel).last, 200);
    expect((trends.state as TrendsLoaded).logicalToday, DateTime(2026, 9, 14));
  });

  testWidgets('after midnight every card still ends on the Diary\'s day', (
    tester,
  ) async {
    final now = DateTime(2026, 9, 15, 3);
    setClock(now);
    await pumpApp(tester, dayStartHours: 8);
    // The first day of the 7, which a window ending on the 15th would drop.
    await logFood(tester, DateTime(2026, 9, 8, 12), 2000);
    await logFood(tester, DateTime(2026, 9, 13, 12), 2000);
    // The 14th is still open, so it does not end the streak of the 13th.
    await logFood(tester, DateTime(2026, 9, 14, 22), 100);

    expect((await readTrends(tester)).keys, [8, 13, 14]);
  });

  // Every range of the pills, each with an entry a second before and one at
  // the day start: on the first day of its window, on its last, and on both
  // nights the clocks change in Berlin.
  for (final dayStart in [0, 4, 8]) {
    for (final (rangeDays, first) in [
      (7, DateTime(2026, 9, 8)),
      (30, DateTime(2026, 8, 16)),
      (90, DateTime(2026, 6, 17)),
      (180, DateTime(2026, 3, 19)),
      (365, DateTime(2025, 9, 15)),
      // "All" starts a day earlier, with the first entry.
      (0, DateTime(2025, 8, 2)),
    ]) {
      testWidgets('the ${rangeDays == 0 ? 'whole' : '$rangeDays-day'} range '
          'splits at the day start, 0$dayStart:00', (tester) async {
        expect(TrendsRangePills.ranges, contains(rangeDays));
        final now = DateTime(2026, 9, 15, dayStart, 0, -1);
        setClock(now);
        await pumpApp(tester, dayStartHours: dayStart);
        final from = rangeDays == 0
            ? CalendarDayCalc.addDays(first, -1)
            : first;
        final expected = <int, _Day>{};
        for (final day in [
          first,
          DateTime(2025, 10, 26),
          DateTime(2026, 3, 29),
          DateTime(2026, 9, 14),
        ]) {
          final at = DateTime(day.year, day.month, day.day, dayStart);
          // Not the clock reading 03:59:59, which Athens skips in March.
          final before = at.subtract(const Duration(seconds: 1));
          await logFood(tester, before, 1000);
          await drink(before, 1000);
          await logFood(tester, at, 2000);
          await drink(at, 2000);
          await burn(at, 50);
          for (final (on, figures) in [
            (
              CalendarDayCalc.addDays(day, -1),
              (kcal: 1000.0, carbs: 200.0, waterMl: 1000),
            ),
            (day, (kcal: 2000.0, carbs: 400.0, waterMl: 2000)),
          ]) {
            if (!on.isBefore(from)) expected[on.day] = figures;
          }
        }

        expect(await readTrends(tester, rangeDays: rangeDays), expected);
      });
    }
  }

  testWidgets('food logged with a picked time shows on the day it was eaten', (
    tester,
  ) async {
    final now = DateTime(2026, 9, 15, 9);
    setClock(now);
    await pumpApp(tester, dayStartHours: 8);
    // 01:30 on the Diary's 12th, as the date and time chips hand it over.
    final eatenAt = LogTime(
      DayBoundaryCalc.momentInLogicalDay(DateTime(2026, 9, 12), 1, 30, 8 * 60),
    );
    addTearDown(eatenAt.dispose);
    await quickAdd(tester, now, 200, eatenAt: eatenAt);

    expect(await readTrends(tester), {
      12: (kcal: 200.0, carbs: 20.0, waterMl: 0),
    });
  });

  testWidgets('food moved over the day start by an edit leaves one day for the '
      'other', (tester) async {
    final day = DateTime(2026, 9, 15);
    setClock(DateTime(2026, 9, 15, 9));
    await pumpApp(tester, dayStartHours: 8);
    await logFood(tester, DateTime(2026, 9, 15, 8, 30), 500);
    const figures = (kcal: 500.0, carbs: 100.0, waterMl: 0);
    expect(await readTrends(tester), {15: figures});
    final id = db.intakeBox.values.single.id;

    await diary.updateIntakeItem(id, {
      'dateTime': DateTime(2026, 9, 15, 7, 59, 59),
    }, day);
    expect(await readTrends(tester), {14: figures});

    await diary.updateIntakeItem(id, {
      'dateTime': DateTime(2026, 9, 15, 8),
    }, DateTime(2026, 9, 14));
    expect(await readTrends(tester), {15: figures});
  });

  testWidgets('the streak counts food eaten after midnight for the day it '
      'completes', (tester) async {
    setClock(DateTime(2026, 9, 15, 3));
    await pumpApp(tester, dayStartHours: 8);
    await logFood(tester, DateTime(2026, 9, 13, 19), 2000);
    // On track only with both: 1200 before midnight, 800 after it.
    await logFood(tester, DateTime(2026, 9, 14, 22), 1200);
    await logFood(tester, DateTime(2026, 9, 15, 1), 800);

    expect((await readTrends(tester)).keys, [13, 14]);
    expect((await diaryDay(tester, DateTime(2026, 9, 13))).onTrack, isTrue);
    expect((await diaryDay(tester, DateTime(2026, 9, 14))).onTrack, isTrue);
  });

  group('changing "Day starts at" later', () {
    testWidgets('moves the days already logged, in the Diary and in Trends', (
      tester,
    ) async {
      final now = DateTime(2026, 9, 15, 9);
      setClock(DateTime(2026, 9, 14, 21));
      await pumpApp(tester);
      await logNight(tester, until: now);
      setClock(now);
      expect(await readTrends(tester), {14: evening, 15: fromMidnight});

      await moveDayStart(8);
      expect(await readTrends(tester), {14: beforeEight, 15: fromEight});

      await moveDayStart(4);
      expect(await readTrends(tester), {14: eveningAndTwo, 15: fromFour});

      // To the minute: 05:00 is before 05:30.
      await moveDayStart(5, 30);
      expect(await readTrends(tester), {14: beforeEight, 15: fromEight});

      await moveDayStart(0);
      expect(await readTrends(tester), {14: evening, 15: fromMidnight});
    });

    testWidgets('leaves food logged for a day picked in the Diary there', (
      tester,
    ) async {
      final now = DateTime(2026, 9, 15, 9);
      setClock(now);
      await pumpApp(tester);
      await logFood(tester, DateTime.utc(2026, 9, 12), 500);
      await burn(DateTime.utc(2026, 9, 12), 100);

      for (final hours in [0, 8, 4, 0]) {
        await moveDayStart(hours);
        expect(await readTrends(tester), {
          12: (kcal: 500.0, carbs: 100.0, waterMl: 0),
        });
      }
    });
  });

  // The Diary's calendar hands out UTC midnights, a JSON import local ones.
  for (final (writer, label) in [
    ('picked in the Diary', DateTime.utc(2026, 9, 12)),
    ('named by an import', DateTime(2026, 9, 12)),
  ]) {
    testWidgets('an entry logged after midnight for another day, $writer, '
        'stays on that day', (tester) async {
      setClock(DateTime(2026, 9, 15, 2));
      await pumpApp(tester, dayStartHours: 8);
      await logFood(tester, label, 500);
      await quickAdd(tester, label, 200);
      await burn(label, 100);

      expect(await readTrends(tester), {
        12: (kcal: 700.0, carbs: 120.0, waterMl: 0),
      });
    });
  }

  testWidgets('the history of a build that filed food by the wall clock is '
      'right after the update', (tester) async {
    final now = DateTime(2026, 9, 15, 9);
    setClock(now);
    await pumpApp(tester);
    // 2.0.2, the version in the report: the day start moved the entries in
    // the Diary, while the rows Trends charts stayed at midnight.
    await logNight(tester, until: now);
    setClock(now);
    await config.setConfigDayStartOffset(8, 0);
    final settings = db.configBox.values.single;
    settings.trackedDaysOffsetMinutes = null;
    await settings.save();

    // What starting the app runs.
    await ensureTrackedDaysRepaired(db, config);

    expect(await readTrends(tester), {14: beforeEight, 15: fromEight});
  });

  testWidgets('a weigh-in keeps its calendar date, whatever the day start', (
    tester,
  ) async {
    setClock(DateTime(2026, 9, 15, 2));
    await pumpApp(tester);
    await addWeight.changeWeight(DateTime(2026, 9, 14), 80);
    // After midnight the dialogs offer the calendar's today.
    await addWeight.changeWeight(DateTime(2026, 9, 15), 79);

    for (final hours in [0, 4, 8]) {
      await moveDayStart(hours);
      await readTrends(tester);
      expect(onTile('weight', '79'), findsOneWidget);
      expect(onTile('weight', 'Sep 15, 2026'), findsOneWidget);
      await openTrendsTile(tester, 'weight');
      final weights = tester
          .widget<LineChart>(
            find.descendant(
              of: find.byType(WeightTrendChart),
              matching: find.byType(LineChart),
            ),
          )
          .data
          .lineBarsData
          .first
          .spots;
      expect(
        [for (final spot in weights) (spot.x, spot.y)],
        [(5, 80), (6, 79)],
        reason: 'day start $hours:00',
      );
      await closeTrendsPage(tester);
    }
  });

  group('on a night the clocks change', () {
    final spring = DateTime(2026, 3, 29);
    final autumn = DateTime(2026, 10, 25);
    // The times below are Berlin's: London and Athens change their clocks on
    // the same nights, but at another hour.
    final skipSpring =
        skipUnlessDayHas(spring, 23, 'spring-forward') != null ||
        spring.timeZoneOffset != const Duration(hours: 1);
    final skipAutumn =
        skipUnlessDayHas(autumn, 25, 'fall-back') != null ||
        autumn.timeZoneOffset != const Duration(hours: 2);

    Future<Map<int, _Day>> logAndRead(
      WidgetTester tester, {
      required int dayStart,
      required List<DateTime> at,
      required DateTime now,
    }) async {
      setClock(at.first);
      await pumpApp(tester, dayStartHours: dayStart);
      for (final (i, time) in at.indexed) {
        await logFood(tester, time, 100.0 * (1 << i));
        await drink(time, 100 * (1 << i));
      }
      setClock(now);
      return readTrends(tester);
    }

    _Day toast(double kcal) =>
        (kcal: kcal, carbs: kcal / 5, waterMl: kcal.round());

    for (final (dayStart, expected) in [
      (0, {28: toast(100), 29: toast(3000)}),
      (4, {28: toast(700), 29: toast(2400)}),
      (8, {28: toast(1500), 29: toast(1600)}),
    ]) {
      testWidgets('forward, with a 0$dayStart:00 day start', (tester) async {
        expect(
          await logAndRead(
            tester,
            dayStart: dayStart,
            at: [
              DateTime(2026, 3, 28, 22, 0, 5),
              DateTime(2026, 3, 29, 1, 30, 5),
              DateTime(2026, 3, 29, 3, 30, 5),
              DateTime(2026, 3, 29, 7, 30, 5),
              DateTime(2026, 3, 29, 8, 30, 5),
            ],
            now: DateTime(2026, 3, 29, 9),
          ),
          expected,
        );
      }, skip: skipSpring);
    }

    for (final (dayStart, expected) in [
      (0, {24: toast(100), 25: toast(3000)}),
      (4, {24: toast(1500), 25: toast(1600)}),
      (8, {24: toast(1500), 25: toast(1600)}),
    ]) {
      testWidgets('back, with a 0$dayStart:00 day start', (tester) async {
        // 02:30 twice: an hour apart, the same on the clock.
        final first = DateTime.utc(2026, 10, 25, 0, 30, 5).toLocal();
        final second = DateTime.utc(2026, 10, 25, 1, 30, 5).toLocal();
        expect([first.hour, second.hour], [2, 2]);
        expect(
          await logAndRead(
            tester,
            dayStart: dayStart,
            at: [
              DateTime(2026, 10, 24, 22, 0, 5),
              first,
              second,
              DateTime(2026, 10, 25, 3, 30, 5),
              DateTime(2026, 10, 25, 8, 30, 5),
            ],
            now: DateTime(2026, 10, 25, 9),
          ),
          expected,
        );
      }, skip: skipAutumn);
    }
  });
}
