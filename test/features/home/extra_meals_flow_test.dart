import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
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
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/copy_to_meal_dialog.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/core/utils/widget/streak_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/water_widget_snapshot.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/dashboard_widget.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/fake_kept_barcodes.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/meals.dart';
import '../../helpers/no_health_export.dart';
import '../../helpers/test_l10n.dart';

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
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 250;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 70;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 100;
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getTodayEntries({
    required int dayStartOffsetTotalMinutes,
  }) async => [];
}

class _NoWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  Future<int> importIfDue() async => 0;
}

class _NoWidget implements CalorieWidgetStore {
  @override
  int generation = 0;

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

class _NoCache extends Fake implements RemoteSearchCacheDataSource {
  @override
  Future<void> touch(String code) async {}
}

class _NoProducts extends Fake implements ProductsRepository {}

class _UnusedAddWater extends Fake implements AddWaterIntakeUsecase {}

class _UnusedDeleteWater extends Fake implements DeleteWaterIntakeUsecase {}

class _UnusedUpdateActivity extends Fake implements UpdateUserActivityUsecase {}

class _NoDiary extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _NoFasting extends Bloc<FastingEvent, FastingState>
    implements FastingBloc {
  _NoFasting() : super(const FastingInitial()) {
    on<FastingEvent>((_, _) {});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _OneProfile extends Fake implements GetProfilesUsecase {
  static final _profile = ProfileEntity(
    id: 'p1',
    name: 'Me',
    createdAt: DateTime(2026, 1, 1),
    boxSuffix: '',
  );

  @override
  List<ProfileEntity> getProfiles() => [_profile];

  @override
  String get activeProfileId => 'p1';

  @override
  ProfileEntity? getActiveProfile() => _profile;
}

class _FakeContext extends Fake implements BuildContext {}

/// 200 kcal per 100 g.
MealEntity _food(String name) => MealEntity(
  code: name,
  name: name,
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: '100 g',
  nutriments: const MealNutrimentsEntity(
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

/// #1562, from adding a food to seeing it on Home and in the Diary, with the
/// real blocs and the real storage underneath.
void main() {
  var boxTag = 0;
  late ConfigDataSource config;
  late IntakeRepository intakes;
  late Box<TrackedDayDBO> trackedDays;
  late MealDetailBloc mealDetail;
  late HomeBloc home;
  late CalendarDayBloc diary;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    final tag = boxTag++;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('extra_flow_${name}_$tag', bytes: Uint8List(0));
    trackedDays = await open<TrackedDayDBO>('days');
    final db = FakeHiveDBProvider(
      configBox: await open<ConfigDBO>('config'),
      intakeBox: await open<IntakeDBO>('intakes'),
      trackedDayBox: trackedDays,
      userActivityBox: await open<UserActivityDBO>('activities'),
    );
    config = ConfigDataSource(db);
    await config.initializeConfig();
    await config.setConfigDisclaimer(true);

    final configRepository = ConfigRepository(config);
    intakes = IntakeRepository(IntakeDataSource(db));
    final dayRepository = TrackedDayRepository(TrackedDayDataSource(db));
    final activities = UserActivityRepository(UserActivityDataSource(db));
    final getConfig = GetConfigUsecase(configRepository);
    final addConfig = AddConfigUsecase(configRepository);
    final getIntake = GetIntakeUsecase(
      intakes,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    final addDay = AddTrackedDayUsecase(dayRepository);
    final getDay = GetTrackedDayUsecase(dayRepository);

    mealDetail = MealDetailBloc(
      AddIntakeUsecase(intakes),
      addDay,
      _KcalGoal(),
      _MacroGoal(),
      getDay,
      _NoProducts(),
      _NoCache(),
    );
    home = HomeBloc(
      getConfig,
      addConfig,
      getIntake,
      DeleteIntakeUsecase(intakes),
      UpdateIntakeUsecase(intakes),
      GetUserActivityUsecase(activities),
      DeleteUserActivityUsecase(activities, configRepository),
      addDay,
      _KcalGoal(),
      _MacroGoal(),
      _UnusedUpdateActivity(),
      _User(),
      _NoWater(),
      _UnusedAddWater(),
      _UnusedDeleteWater(),
      calorieWidgetStore: _NoWidget(),
    );
    diary = CalendarDayBloc(
      GetUserActivityUsecase(activities),
      getIntake,
      DeleteIntakeUsecase(intakes),
      DeleteUserActivityUsecase(activities, configRepository),
      getDay,
      addDay,
      UpdateIntakeUsecase(intakes),
      _UnusedUpdateActivity(),
      getConfig,
      addConfig,
    );
    locator
      ..registerSingleton<HomeBloc>(home)
      ..registerSingleton<CalendarDayBloc>(diary)
      ..registerSingleton<MealDetailBloc>(mealDetail)
      ..registerSingleton<DiaryBloc>(_NoDiary())
      ..registerFactory<FastingBloc>(_NoFasting.new)
      ..registerSingleton<ImportWorkoutsUsecase>(_NoWorkouts())
      ..registerSingleton<ExportDiaryToHealthUsecase>(NoHealthExport())
      ..registerSingleton<GetProfilesUsecase>(_OneProfile())
      ..registerSingleton<KeptBarcodeRepository>(FakeKeptBarcodeRepository());
  });

  tearDown(() async {
    await home.close();
    await diary.close();
    await mealDetail.close();
    await locator.reset();
  });

  Future<void> log(
    String food,
    IntakeTypeEntity meal, {
    String grams = '100',
  }) => mealDetail.addIntake(
    _FakeContext(),
    'g',
    grams,
    meal,
    _food(food),
    DateTime.now(),
  );

  Future<HomeLoadedState> loadHome() async {
    final loaded = home.stream.firstWhere((s) => s is HomeLoadedState);
    home.add(const LoadItemsEvent());
    return await loaded as HomeLoadedState;
  }

  Future<CalendarDayLoaded> loadDiary() async {
    final loaded = diary.stream.firstWhere((s) => s is CalendarDayLoaded);
    diary.add(LoadCalendarDayEvent(DateTime.now()));
    return await loaded as CalendarDayLoaded;
  }

  TrackedDayDBO today() => trackedDays.get(DateTime.now().toParsedDay())!;

  test('off: no extra sections, on Home or in the Diary', () async {
    await log('Apple', IntakeTypeEntity.snack);

    final state = await loadHome();
    expect(state.extraMeals, isEmpty);
    expect(state.snackIntakeList.map((i) => i.meal.name), ['Apple']);
    expect(state.totalKcalSupplied, 200);
    expect((await loadDiary()).extraMeals, isEmpty);
  });

  test('on: a food added to an extra meal is listed there, counts toward the '
      'day, and leaves the four targets as they were', () async {
    final before = await loadHome();
    final supper = IntakeTypeEntity.extra('Supper');
    await config.setConfigMeals(mealsWith(['Second breakfast', 'Supper']));
    await log('Apple', IntakeTypeEntity.snack);
    await log('Toast', supper, grams: '150');

    final state = await loadHome();
    expect(state.extraMeals.map((m) => m.type.extraMeal), [
      'Second breakfast',
      'Supper',
    ]);
    expect(state.extraMeals.first.intakes, isEmpty);
    expect(state.extraMeals.last.intakes.single.meal.name, 'Toast');
    expect(state.snackIntakeList.map((i) => i.meal.name), ['Apple']);
    expect(state.totalKcalSupplied, 500);
    expect(state.totalCarbsIntake, 100);
    expect(today().caloriesTracked, 500);
    List<double> targets(HomeLoadedState s) => [
      s.breakfastKcalTarget,
      s.lunchKcalTarget,
      s.dinnerKcalTarget,
      s.snackKcalTarget,
    ];
    expect(targets(state), targets(before));
    expect(targets(state).reduce((a, b) => a + b), state.totalKcalDaily);

    final day = await loadDiary();
    expect(day.extraMeals, state.extraMeals);
  });

  test('a change of the order alone reaches Home and the Diary', () async {
    final supper = IntakeTypeEntity.extra('Supper');
    await config.setConfigMeals(mealsWith(['Supper']));
    expect((await loadHome()).meals.last, supper);
    expect((await loadDiary()).meals.last, supper);

    final moved = [supper, ...mealsWith([])];
    await config.setConfigMeals(moved);

    expect((await loadHome()).meals, moved);
    expect((await loadDiary()).meals, moved);
  });

  test('taking a meal off the list keeps the day that has entries in it, '
      'until the last one is deleted', () async {
    await config.setConfigMeals(mealsWith(['Supper']));
    await log('Toast', IntakeTypeEntity.extra('Supper'));
    await config.setConfigMeals(mealsWith([]));

    var state = await loadHome();
    expect(state.extraMeals.single.type.extraMeal, 'Supper');
    expect(state.totalKcalSupplied, 200);

    await home.deleteIntakeItem(state.extraMeals.single.intakes.single);

    state = await loadHome();
    expect(state.extraMeals, isEmpty);
    expect(state.totalKcalSupplied, 0);
    expect(today().caloriesTracked, 0);
  });

  test('changing the amount of an entry keeps it in its meal', () async {
    await log('Toast', IntakeTypeEntity.extra('Supper'));
    final entry = (await loadHome()).extraMeals.single.intakes.single;

    await home.updateIntakeItem(entry.id, {'amount': 50.0});

    final state = await loadHome();
    expect(state.extraMeals.single.intakes.single.amount, 50);
    expect(today().caloriesTracked, 100);
  });

  test('the sort order of an extra meal is its own', () async {
    await config.setConfigMeals(mealsWith(['snack']));
    await diary.setDiarySortPreference(IntakeTypeEntity.extra('snack').key, 1);

    expect((await loadDiary()).diarySortPreferences, {'extra:snack': 1});
  });

  testWidgets('an entry dragged on Home moves into an extra meal and out of '
      'it again', (tester) async {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await config.setConfigMeals(mealsWith(['Supper']));
      await log('Toast', IntakeTypeEntity.snack);
      await loadHome();
    });
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: HomePage()),
        ),
      ),
    );
    await tester.pump();

    /// Drops the only entry on the section of [meal].
    Future<HomeLoadedState> dropOn(IntakeTypeEntity meal) async {
      final state = home.state as HomeLoadedState;
      final entry = [
        ...state.snackIntakeList,
        ...state.extraMeals.single.intakes,
      ].single;
      final target = tester.widget<DragTarget<IntakeEntity>>(
        find.descendant(
          of: find.byWidgetPredicate(
            (widget) =>
                widget is IntakeVerticalList &&
                widget.addMealType.getIntakeType() == meal,
          ),
          matching: find.byType(DragTarget<IntakeEntity>),
        ),
      );
      await tester.runAsync(() async {
        final reloaded = home.stream.firstWhere(
          (state) =>
              state is HomeLoadedState &&
              [
                ...state.snackIntakeList,
                ...state.extraMeals.single.intakes,
              ].every((intake) => intake.type == meal),
        );
        target.onAcceptWithDetails!(
          DragTargetDetails(data: entry, offset: Offset.zero),
        );
        await reloaded;
      });
      await tester.pump();
      return home.state as HomeLoadedState;
    }

    var state = await dropOn(IntakeTypeEntity.extra('Supper'));
    expect(state.snackIntakeList, isEmpty);
    expect(state.extraMeals.single.intakes.single.meal.name, 'Toast');
    expect(state.totalKcalSupplied, 200);
    expect(today().caloriesTracked, 200);

    state = await dropOn(IntakeTypeEntity.snack);
    expect(state.snackIntakeList.single.meal.name, 'Toast');
    expect(state.extraMeals.single.intakes, isEmpty);
    expect(today().caloriesTracked, 200);
  });

  testWidgets('Home shows the extra meals in their place, with a plus of '
      'their own and no target', (tester) async {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final usual = mealsWith([]);
      await config.setConfigMeals([
        usual.first,
        IntakeTypeEntity.extra('Second breakfast'),
        ...usual.skip(1),
      ]);
      // Off the list, but with an entry today.
      await log('Toast', IntakeTypeEntity.extra('Supper'));
      await log('Soup', IntakeTypeEntity.lunch);
      await log('Apple', IntakeTypeEntity.extra('Second breakfast'));
      await loadHome();
    });

    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: HomePage()),
        ),
      ),
    );
    await tester.pump();

    double top(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(
      [
        l10nEn.breakfastLabel,
        'Second breakfast',
        l10nEn.lunchLabel,
        l10nEn.dinnerLabel,
        l10nEn.snackLabel,
        'Supper',
      ].map(top),
      isSorted<num>(),
    );
    expect(find.text('Toast'), findsOneWidget);
    expect(find.text('0 / 200 kcal'), findsOneWidget, reason: 'snack');
    expect(find.textContaining('200 kcal'), findsWidgets);
    expect(
      find.bySemanticsLabel(l10nEn.addToSectionLabel('Supper')),
      findsOneWidget,
    );
    expect(find.text(l10nEn.homeFirstMealHint), findsNothing);

    // The foods behind a macro (#1266) name their meals in the same order.
    expect(
      tester
          .widget<DashboardWidget>(find.byType(DashboardWidget))
          .intakes
          .map((intake) => intake.meal.name),
      ['Apple', 'Soup', 'Toast'],
    );

    // "Copy to other meal" (#842) offers them in the same order.
    await tester.tap(find.byTooltip(l10nEn.sectionOptionsLabel('Supper')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.copyToOtherMealLabel));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<Text>(
            find.descendant(
              of: find.descendant(
                of: find.byType(CopyToMealDialog),
                matching: find.byType(ListTile),
              ),
              matching: find.byType(Text),
            ),
          )
          .map((text) => text.data),
      [
        l10nEn.breakfastLabel,
        'Second breakfast',
        l10nEn.lunchLabel,
        l10nEn.dinnerLabel,
        l10nEn.snackLabel,
      ],
    );
  });
}
