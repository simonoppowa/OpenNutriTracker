import 'dart:async';
import 'dart:typed_data';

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
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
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
import 'package:opennutritracker/core/presentation/widgets/placeholder_card.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_get_profiles.dart';
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/fake_kept_barcodes.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/no_weight_export.dart';
import '../../helpers/test_l10n.dart';

/// The boxes of two profiles, so that a switch swaps what a write reaches.
class _TwoProfilesDb extends FakeHiveDBProvider {
  final Box<IntakeDBO> firstIntakes;
  final Box<IntakeDBO> otherIntakes;
  final Box<TrackedDayDBO> firstDays;
  final Box<TrackedDayDBO> otherDays;
  bool switched = false;

  _TwoProfilesDb({
    super.configBox,
    super.userActivityBox,
    required this.firstIntakes,
    required this.otherIntakes,
    required this.firstDays,
    required this.otherDays,
  });

  @override
  Box<IntakeDBO> get intakeBox => switched ? otherIntakes : firstIntakes;

  @override
  Box<TrackedDayDBO> get trackedDayBox => switched ? otherDays : firstDays;
}

/// The write that fails. Moving a food neither adds nor deletes an entry; it
/// did once, and a failed delete left the food in both meals.
enum _Fails { add, delete, move }

class _Intakes extends IntakeDataSource {
  _Fails? fails;

  /// Holds a write open, as a slow disk would.
  Completer<void>? gate;

  _Intakes(super.db);

  Future<void> _hit(_Fails write) async {
    await gate?.future;
    if (fails == write) throw StateError('disk full');
  }

  @override
  Future<void> addIntake(IntakeDBO intakeDBO) async {
    await _hit(_Fails.add);
    await super.addIntake(intakeDBO);
  }

  @override
  Future<void> deleteIntakeFromId(String intakeId) async {
    await _hit(_Fails.delete);
    await super.deleteIntakeFromId(intakeId);
  }

  @override
  Future<bool> moveIntake(
    String intakeId,
    IntakeTypeDBO type, {
    String? extraMeal,
  }) async {
    await _hit(_Fails.move);
    return super.moveIntake(intakeId, type, extraMeal: extraMeal);
  }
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

class _User extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getTodayEntries({
    int dayStartOffsetTotalMinutes = 0,
  }) async => const [];
}

class _AddWater extends Fake implements AddWaterIntakeUsecase {}

class _DeleteWater extends Fake implements DeleteWaterIntakeUsecase {}

class _NoWidget extends Fake implements CalorieWidgetStore {
  @override
  int get generation => 0;

  @override
  Future<void> write(
    CalorieWidgetSnapshot snapshot,
    CalorieWidgetLabels labels, {
    int? generation,
  }) async {}
}

class _NoWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  Future<int> importIfDue() async => 0;
}

class _NoProducts extends Fake implements ProductsRepository {}

class _NoCache extends Fake implements RemoteSearchCacheDataSource {}

class _ActivityDetail extends Fake implements ActivityDetailBloc {}

class _NoFast extends Fake implements FastingBloc {
  @override
  FastingState get state => FastingInitial();

  @override
  Stream<FastingState> get stream => const Stream.empty();

  @override
  void add(FastingEvent event) {}

  @override
  Future<void> close() async {}
}

/// 200 kcal per 100 g, with a photo.
MealDBO _meal(String name) => MealDBO(
  code: null,
  name: name,
  brands: 'Bakery',
  thumbnailImageUrl: null,
  mainImageUrl: null,
  localImagePath: 'user_images/$name.jpg',
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: 100,
  servingUnit: 'g',
  servingSize: '1 slice',
  nutriments: MealNutrimentsDBO(
    energyKcal100: 200,
    carbohydrates100: 40,
    fat100: 2,
    proteins100: 6,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceDBO.custom,
);

DateTime _eatenAt(DateTime day) =>
    DateTime(day.year, day.month, day.day, 8, 30);

/// Dragging a logged food to another meal leaves it in exactly one meal, and
/// a move that fails says so.
void main() {
  var boxTag = 0;

  late _TwoProfilesDb db;
  late _Intakes intakes;
  late DateTime today;

  setUpAll(registerHiveAdaptersOnce);

  tearDown(() async => locator.reset());

  Future<Box<T>> openBox<T>(String name) =>
      Hive.openBox<T>('move_food_${name}_${boxTag++}', bytes: Uint8List(0));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Widget app(Widget page) => ChangeNotifierProvider(
    create: (_) => EnergyUnitProvider(),
    child: MaterialApp(
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      home: Scaffold(body: page),
    ),
  );

  TrackedDayDBO row() => TrackedDayDBO(
    day: today,
    calorieGoal: 2000,
    caloriesTracked: 300,
    carbsGoal: 250,
    carbsTracked: 60,
    fatGoal: 70,
    fatTracked: 3,
    proteinGoal: 100,
    proteinTracked: 9,
  );

  /// Opens Home on a day with a toast of 200 kcal for breakfast and an
  /// apple of 100 kcal for lunch. The other profile has a row of its own.
  Future<void> open(WidgetTester tester) async {
    db = _TwoProfilesDb(
      configBox: await openBox<ConfigDBO>('config'),
      userActivityBox: await openBox<UserActivityDBO>('activity'),
      firstIntakes: await openBox<IntakeDBO>('intake'),
      otherIntakes: await openBox<IntakeDBO>('other_intake'),
      firstDays: await openBox<TrackedDayDBO>('day'),
      otherDays: await openBox<TrackedDayDBO>('other_day'),
    );
    final configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();
    final config = ConfigRepository(configDataSource);
    await AddConfigUsecase(config).setConfigDisclaimer(true);
    final now = DateTime.now();
    today = DateTime(now.year, now.month, now.day);

    intakes = _Intakes(db);
    final intakeRepository = IntakeRepository(intakes);
    final activities = UserActivityRepository(UserActivityDataSource(db));
    final days = TrackedDayRepository(TrackedDayDataSource(db));
    for (final (id, name, amount, type) in [
      ('toast', 'Toast', 100.0, IntakeTypeDBO.breakfast),
      ('apple', 'Apple', 50.0, IntakeTypeDBO.lunch),
    ]) {
      await db.firstIntakes.add(
        IntakeDBO(
          id: id,
          unit: 'g',
          amount: amount,
          type: type,
          meal: _meal(name),
          dateTime: _eatenAt(today),
          loggedUtcOffsetMinutes: _eatenAt(today).timeZoneOffset.inMinutes,
        ),
      );
    }
    await db.firstDays.put(today.toParsedDay(), row());
    await db.otherDays.put(today.toParsedDay(), row());

    final getConfig = GetConfigUsecase(config);
    final getIntake = GetIntakeUsecase(
      intakeRepository,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    final getTrackedDay = GetTrackedDayUsecase(days);
    final getActivity = GetUserActivityUsecase(activities);
    final deleteIntake = DeleteIntakeUsecase(intakeRepository);
    final deleteActivity = DeleteUserActivityUsecase(activities, config);
    final updateIntake = UpdateIntakeUsecase(intakeRepository);
    final updateActivity = UpdateUserActivityUsecase(activities, _User());
    final addTrackedDay = AddTrackedDayUsecase(days);
    locator
      ..registerSingleton<HomeBloc>(
        HomeBloc(
          getConfig,
          AddConfigUsecase(config),
          getIntake,
          deleteIntake,
          updateIntake,
          getActivity,
          deleteActivity,
          addTrackedDay,
          _KcalGoal(),
          _MacroGoal(),
          updateActivity,
          _User(),
          _NoWater(),
          _AddWater(),
          _DeleteWater(),
          calorieWidgetStore: _NoWidget(),
        ),
      )
      ..registerSingleton<DiaryBloc>(
        DiaryBloc(getTrackedDay, getConfig, getIntake),
      )
      ..registerSingleton<CalendarDayBloc>(
        CalendarDayBloc(
          getActivity,
          getIntake,
          deleteIntake,
          deleteActivity,
          getTrackedDay,
          addTrackedDay,
          updateIntake,
          updateActivity,
          getConfig,
          AddConfigUsecase(config),
        ),
      )
      ..registerSingleton<ImportWorkoutsUsecase>(_NoWorkouts())
      ..registerSingleton<ExportWeightsToHealthUsecase>(NoWeightExport())
      ..registerSingleton<KeptBarcodeRepository>(FakeKeptBarcodeRepository())
      // The real one, so that a move could add an entry through it.
      ..registerFactory<MealDetailBloc>(
        () => MealDetailBloc(
          AddIntakeUsecase(intakeRepository),
          addTrackedDay,
          _KcalGoal(),
          _MacroGoal(),
          getTrackedDay,
          _NoProducts(),
          _NoCache(),
          deleteIntake: deleteIntake,
        ),
      )
      ..registerSingleton<ActivityDetailBloc>(_ActivityDetail())
      ..registerSingleton<GetProfilesUsecase>(FakeGetProfiles(1))
      ..registerFactory<FastingBloc>(_NoFast.new);

    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(const HomePage()));
    await settle(tester);
  }

  Finder section(AddMealType type) => find.byWidgetPredicate(
    (widget) => widget is IntakeVerticalList && widget.addMealType == type,
  );

  /// Holds the card of [name], moves it over the meal [type] and lets go.
  Future<void> drag(WidgetTester tester, String name, AddMealType type) async {
    final card = find.text(name);
    await tester.ensureVisible(card);
    final finger = await tester.startGesture(tester.getCenter(card));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await finger.moveTo(
      tester.getCenter(
        find.descendant(
          of: section(type),
          matching: find.byType(PlaceholderCard),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await finger.up();
    await settle(tester);
  }

  List<(String, IntakeTypeDBO)> stored(Box<IntakeDBO> box) => [
    for (final dbo in box.values) (dbo.meal.name!, dbo.type),
  ];

  const before = [
    ('Toast', IntakeTypeDBO.breakfast),
    ('Apple', IntakeTypeDBO.lunch),
  ];
  const moved = [
    ('Toast', IntakeTypeDBO.dinner),
    ('Apple', IntakeTypeDBO.lunch),
  ];

  /// The first profile holds [entries], and no total of either changed.
  void expectStored(List<(String, IntakeTypeDBO)> entries) {
    expect(stored(db.firstIntakes), entries);
    expect(db.firstIntakes.values.map((dbo) => dbo.id), ['toast', 'apple']);
    for (final box in [db.firstDays, db.otherDays]) {
      final day = box.values.single;
      expect(
        [
          day.caloriesTracked,
          day.carbsTracked,
          day.fatTracked,
          day.proteinTracked,
        ],
        [300, 60, 3, 9],
      );
    }
  }

  void expectShownIn(AddMealType type) {
    expect(find.text('Toast'), findsOneWidget);
    expect(
      find.descendant(of: section(type), matching: find.text('Toast')),
      findsOneWidget,
    );
  }

  final failed = find.text(l10nEn.customMealsChangeFailedSnackbar);

  testWidgets('a dragged food moves with everything it was logged with', (
    tester,
  ) async {
    await open(tester);
    await drag(tester, 'Toast', AddMealType.dinnerType);

    expect(tester.takeException(), isNull);
    expectStored(moved);
    expectShownIn(AddMealType.dinnerType);
    expect(find.byType(SnackBar), findsNothing);
    final toast = db.firstIntakes.values.first;
    expect((toast.amount, toast.unit), (100, 'g'));
    expect(toast.dateTime, _eatenAt(today));
    expect(
      toast.loggedUtcOffsetMinutes,
      _eatenAt(today).timeZoneOffset.inMinutes,
    );
    expect(toast.meal.localImagePath, 'user_images/Toast.jpg');
  });

  for (final write in [_Fails.add, _Fails.delete]) {
    testWidgets('moving a food needs no ${write.name} that could fail', (
      tester,
    ) async {
      await open(tester);
      intakes.fails = write;
      await drag(tester, 'Toast', AddMealType.dinnerType);

      expect(tester.takeException(), isNull);
      expectStored(moved);
      expectShownIn(AddMealType.dinnerType);
    });
  }

  testWidgets('a move that fails says so once, changes nothing, and works '
      'when tried again', (tester) async {
    await open(tester);
    intakes.fails = _Fails.move;
    await drag(tester, 'Toast', AddMealType.dinnerType);

    expect(tester.takeException(), isNull);
    expectStored(before);
    expectShownIn(AddMealType.breakfastType);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(failed, findsOneWidget);

    // Shown once: nothing else is waiting behind it.
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.byType(SnackBar), findsNothing);

    intakes.fails = null;
    await drag(tester, 'Toast', AddMealType.dinnerType);
    expectStored(moved);
    expectShownIn(AddMealType.dinnerType);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a food dropped on its own meal is not written', (tester) async {
    await open(tester);
    intakes.fails = _Fails.move;
    await drag(tester, 'Toast', AddMealType.breakfastType);

    expectStored(before);
    expectShownIn(AddMealType.breakfastType);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a food deleted during the drag does not come back', (
    tester,
  ) async {
    await open(tester);
    await db.firstIntakes.deleteAt(0);
    await drag(tester, 'Toast', AddMealType.dinnerType);

    expect(tester.takeException(), isNull);
    expect(stored(db.firstIntakes), [('Apple', IntakeTypeDBO.lunch)]);
    expect(find.text('Toast'), findsNothing);
    expect(db.firstDays.values.single.caloriesTracked, 300);
  });

  testWidgets('a food moved after midnight leaves the totals of its day', (
    tester,
  ) async {
    await open(tester);
    // Home still lists the day it was opened on.
    DayBoundaryCalc.clock = () => DateUtils.addDaysToDate(today, 1);
    addTearDown(() => DayBoundaryCalc.clock = DateTime.now);
    await drag(tester, 'Toast', AddMealType.dinnerType);

    expectStored(moved);
  });

  testWidgets('a move that waited behind a profile switch changes neither '
      'profile', (tester) async {
    await open(tester);
    final release = Completer<void>();
    // The lock is global: held on, it would hang the next tests.
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    final held = withTrackedDayLock(() => release.future);
    final switched = withProfileSwitchLock(() async => db.switched = true);
    await drag(tester, 'Toast', AddMealType.dinnerType);
    release.complete();
    await settle(tester);
    await held;
    await switched;

    expect(tester.takeException(), isNull);
    expectStored(before);
    expect(db.otherIntakes.values, isEmpty);
    expect(failed, findsNothing);
  });

  testWidgets('a drop while the profile is being switched changes neither '
      'profile', (tester) async {
    await open(tester);
    final release = Completer<void>();
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    final switched = withProfileSwitchLock(() async {
      await release.future;
      db.switched = true;
    });
    await drag(tester, 'Toast', AddMealType.dinnerType);
    release.complete();
    await settle(tester);
    await switched;

    expect(tester.takeException(), isNull);
    expectStored(before);
    expect(db.otherIntakes.values, isEmpty);
    expect(failed, findsNothing);
  });

  testWidgets('a drop after the profile was switched adds nothing to the '
      'other profile', (tester) async {
    await open(tester);
    await withProfileSwitchLock(() async => db.switched = true);
    await drag(tester, 'Toast', AddMealType.dinnerType);

    expect(tester.takeException(), isNull);
    expectStored(before);
    expect(db.otherIntakes.values, isEmpty);
  });

  for (final fails in [false, true]) {
    testWidgets('a profile switch waits for a move that '
        '${fails ? 'fails' : 'works'}', (tester) async {
      await open(tester);
      final gate = Completer<void>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      intakes.gate = gate;
      intakes.fails = fails ? _Fails.move : null;
      await drag(tester, 'Toast', AddMealType.dinnerType);
      final switched = withProfileSwitchLock(() async => db.switched = true);
      await settle(tester);
      expect(db.switched, isFalse);
      gate.complete();
      await settle(tester);
      await switched;

      expect(tester.takeException(), isNull);
      expectStored(fails ? before : moved);
      expect(db.otherIntakes.values, isEmpty);
      expect(failed, fails ? findsOneWidget : findsNothing);
    });
  }
}
