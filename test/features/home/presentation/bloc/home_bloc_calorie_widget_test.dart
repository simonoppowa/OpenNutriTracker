import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/book_queued_water_usecase.dart';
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
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/core/utils/widget/streak_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/water_widget_snapshot.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../fixture/user_entity_fixtures.dart';
import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

/// Today's intake, read meal by meal. [duringLoad] runs at the first read,
/// standing in for whatever happens while the load is still reading.
class _Intake extends Fake implements GetIntakeUsecase {
  final void Function() duringLoad;
  final List<IntakeEntity> breakfast;
  final List<IntakeEntity> lunch;
  final List<IntakeEntity> extraMeals;

  _Intake(
    this.duringLoad, {
    this.breakfast = const [],
    this.lunch = const [],
    this.extraMeals = const [],
  });

  @override
  Future<List<IntakeEntity>> getTodayBreakfastIntake({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    duringLoad();
    return breakfast;
  }

  @override
  Future<List<IntakeEntity>> getTodayLunchIntake({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => lunch;

  @override
  Future<List<IntakeEntity>> getTodayDinnerIntake({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];

  @override
  Future<List<IntakeEntity>> getTodaySnackIntake({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];

  @override
  Future<List<IntakeEntity>> getTodayExtraMealIntakes({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => extraMeals;
}

class _NoActivities extends Fake implements GetUserActivityUsecase {
  @override
  Future<List<UserActivityEntity>> getTodayUserActivity({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];
}

class _Water extends Fake implements GetWaterIntakeUsecase {
  final List<int> amountsMl;

  /// What the widget's button added, once it is in the diary.
  List<int> added = [];

  _Water(this.amountsMl);

  @override
  Future<List<WaterIntakeEntity>> getTodayEntries({
    required int dayStartOffsetTotalMinutes,
  }) async => [
    for (final (i, ml) in [...amountsMl, ...added].indexed)
      WaterIntakeEntity(
        id: '$i',
        dateTime: DateTime(2026, 10, 5, 12),
        amountMl: ml,
      ),
  ];
}

/// Books [queued] into [water], like the use case once per entry.
class _Booking extends Fake implements BookQueuedWaterUsecase {
  final List<int> queued;
  final _Water water;
  final Completer<void>? lock;
  final bool fails;
  int runs = 0;

  _Booking(this.queued, this.water, {this.lock, this.fails = false});

  @override
  String profileId = 'me';

  @override
  Future<bool> book() async {
    runs++;
    await lock?.future;
    if (fails) throw StateError('no channel');
    if (queued.isEmpty) return false;
    water.added = [...water.added, ...queued];
    queued.clear();
    return true;
  }
}

/// The day's own goals, as the nutrient panel reads them.
class _TrackedDay extends Fake implements GetTrackedDayUsecase {
  final TrackedDayEntity? day;
  final bool fails;
  final asked = <DateTime>[];

  _TrackedDay(this.day, {this.fails = false});

  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async {
    asked.add(day);
    if (fails) throw StateError('tracked day box is closed');
    return this.day;
  }
}

IntakeEntity _fibreRichIntake() => IntakeEntity(
  id: 'fibre-meal',
  unit: 'g',
  amount: 200,
  type: IntakeTypeEntity.breakfast,
  dateTime: DateTime(2026, 10, 5, 8),
  meal: MealEntity(
    code: 'test',
    name: 'test meal',
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: 'g',
    servingSize: null,
    source: MealSourceEntity.custom,
    nutriments: MealNutrimentsEntity(
      energyKcal100: 100,
      carbohydrates100: 0,
      fat100: 0,
      proteins100: 0,
      sugars100: null,
      saturatedFat100: null,
      fiber100: 5,
      sodium100: 400,
    ),
  ),
);

class _User extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  final double goal;

  _KcalGoal([this.goal = 2000]);

  final requestedDays = <DateTime?>[];

  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async {
    requestedDays.add(day);
    return goal;
  }
}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {
  final double carbs;
  final double fats;
  final double proteins;

  _MacroGoal({this.carbs = 0, this.fats = 0, this.proteins = 0});

  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => carbs;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => fats;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => proteins;
}

class _TrackedDays extends Fake implements GetTrackedDayUsecase {
  final List<TrackedDayEntity>? days;
  late DateTime end;

  /// Without [days] the read fails.
  _TrackedDays(this.days);

  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async {
    this.end = end;
    return days ?? (throw StateError('box closed'));
  }
}

/// Drops a write from before a clear, as [HomeWidgetCalorieStore] does.
class _RecordingStore implements CalorieWidgetStore {
  final written = <CalorieWidgetSnapshot>[];
  final streaks = <StreakWidgetSnapshot>[];
  final water = <WaterWidgetSnapshot>[];
  final bool waterFails;

  _RecordingStore({this.waterFails = false});

  @override
  int generation = 0;

  @override
  Future<void> write(
    CalorieWidgetSnapshot snapshot,
    CalorieWidgetLabels labels, {
    int? generation,
  }) async {
    if (generation != null && generation != this.generation) return;
    written.add(snapshot);
  }

  @override
  Future<void> writeStreak(
    StreakWidgetSnapshot streak,
    S s, {
    int? generation,
  }) async {
    if (generation != null && generation != this.generation) return;
    streaks.add(streak);
  }

  @override
  Future<void> writeWater(
    WaterWidgetSnapshot water,
    S s, {
    int? generation,
  }) async {
    if (generation != null && generation != this.generation) return;
    if (waterFails) throw StateError('no widget');
    this.water.add(water);
  }

  @override
  Future<void> clear() async => generation++;

  @override
  Future<void> relabel(S s) async {}
}

void main() {
  setUpAll(registerHiveAdaptersOnce);

  tearDown(() => DayBoundaryCalc.clock = DateTime.now);

  var boxTag = 0;
  late ConfigDataSource configs;

  /// A Home whose load runs [duringLoad] at its first intake read.
  Future<HomeBloc> home(
    CalorieWidgetStore store, {
    void Function()? duringLoad,
    bool showEnergyAndMacros = true,
    GetTrackedDayUsecase? trackedDays,
    List<int> waterMl = const [],
    _Water? water,
    BookQueuedWaterUsecase? bookQueuedWater,
    _KcalGoal? kcalGoal,
    int? waterGoalMl,
    bool showMealKcalTargets = true,
    Map<int, int> weekdayKcalTargets = const {},
    GetMacroGoalUsecase? macroGoals,
    List<IntakeEntity> breakfast = const [],
    List<IntakeEntity> lunch = const [],
    List<IntakeEntity> extraMeals = const [],
    Map<String, bool>? nutrientVisibility,
  }) async {
    final db = FakeHiveDBProvider(
      configBox: await Hive.openBox<ConfigDBO>(
        'home_widget_config_${boxTag++}',
        bytes: Uint8List(0),
      ),
    );
    configs = ConfigDataSource(db);
    await configs.initializeConfig();
    await configs.setConfigDayStartOffsetHours(4);
    if (!showEnergyAndMacros) await configs.setConfigShowEnergyAndMacros(false);
    if (waterGoalMl != null) {
      await configs.setConfigDailyWaterGoalMl(waterGoalMl);
    }
    await configs.setConfigShowMealKcalTargets(showMealKcalTargets);
    await configs.setConfigWeekdayKcalTargets(weekdayKcalTargets);
    if (nutrientVisibility != null) {
      await configs.setConfigNutrientPanelVisibility(nutrientVisibility);
    }
    final configRepository = ConfigRepository(configs);

    final bloc = HomeBloc(
      GetConfigUsecase(configRepository),
      AddConfigUsecase(configRepository),
      _Intake(
        duringLoad ?? () {},
        breakfast: breakfast,
        lunch: lunch,
        extraMeals: extraMeals,
      ),
      _UnusedDeleteIntakeUsecase(),
      _UnusedUpdateIntakeUsecase(),
      _NoActivities(),
      _UnusedDeleteUserActivityUsecase(),
      _UnusedAddTrackedDayUsecase(),
      kcalGoal ?? _KcalGoal(),
      macroGoals ?? _MacroGoal(),
      _UnusedUpdateUserActivityUsecase(),
      _User(),
      water ?? _Water(waterMl),
      _UnusedAddWaterIntakeUsecase(),
      _UnusedDeleteWaterIntakeUsecase(),
      calorieWidgetStore: store,
      getTrackedDayUsecase: trackedDays,
      bookQueuedWater: bookQueuedWater,
    );
    addTearDown(bloc.close);
    return bloc;
  }

  Future<void> load(HomeBloc bloc) async {
    bloc.add(const LoadItemsEvent());
    await bloc.stream.firstWhere((state) => state is HomeLoadedState);
    await pumpEventQueue();
  }

  for (final (shown, targets) in [
    (true, [600, 800, 400, 200]),
    (false, [0, 0, 0, 0]),
  ]) {
    test('per-meal targets are $targets when their switch is $shown, with '
        'the shares and the daily goal unchanged (#1642)', () async {
      final bloc = await home(_RecordingStore(), showMealKcalTargets: shown);
      await load(bloc);

      final state = bloc.state as HomeLoadedState;
      expect([
        state.breakfastKcalTarget,
        state.lunchKcalTarget,
        state.dinnerKcalTarget,
        state.snackKcalTarget,
      ], targets);
      expect(
        [
          state.breakfastSharePct,
          state.lunchSharePct,
          state.dinnerSharePct,
          state.snackSharePct,
        ],
        [30, 40, 20, 10],
      );
      expect(state.totalKcalDaily, 2000);
    });
  }

  test('switching the per-meal targets off while Home is still loading '
      'leaves them off (#1642)', () async {
    late final HomeBloc bloc;
    var switched = false;
    bloc = await home(
      _RecordingStore(),
      // The load has already read the config with the targets on.
      duringLoad: () {
        if (switched) return;
        switched = true;
        unawaited(configs.setConfigShowMealKcalTargets(false));
        bloc.add(const LoadItemsEvent());
      },
    );

    await load(bloc);

    final state = bloc.state as HomeLoadedState;
    expect(
      [
        state.breakfastKcalTarget,
        state.lunchKcalTarget,
        state.dinnerKcalTarget,
        state.snackKcalTarget,
      ],
      [0, 0, 0, 0],
    );
  });

  test('a load that crosses the day boundary stamps the widget with the day '
      'it read, not the one it finished in', () async {
    // Starts at 03:59:59 under a 04:00 boundary, still reading at 04:00.
    DayBoundaryCalc.clock = () => DateTime(2026, 10, 5, 3, 59, 59);
    final store = _RecordingStore();
    final bloc = await home(
      store,
      duringLoad: () =>
          DayBoundaryCalc.clock = () => DateTime(2026, 10, 5, 4, 0, 1),
    );

    await load(bloc);

    final snapshot = store.written.single;
    expect(snapshot.dayId, '2026-10-04');
    expect(
      snapshot.isCurrentAt(DayBoundaryCalc.clock()),
      isFalse,
      reason: 'the extension must expire it, not show it as the 5th',
    );
  });

  test('a load that crosses the day boundary asks for the goal of the day it '
      'read, and names that weekday if it has a target (#749)', () async {
    // 2026-10-04 is a Sunday.
    for (final (targets, weekday) in [
      ({DateTime.sunday: 2000}, DateTime.sunday),
      ({DateTime.monday: 2000}, null),
    ]) {
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 5, 3, 59, 59);
      final kcalGoal = _KcalGoal();
      final bloc = await home(
        _RecordingStore(),
        duringLoad: () =>
            DayBoundaryCalc.clock = () => DateTime(2026, 10, 5, 4, 0, 1),
        kcalGoal: kcalGoal,
        weekdayKcalTargets: targets,
      );

      await load(bloc);

      expect(kcalGoal.requestedDays, [DateTime.utc(2026, 10, 4)]);
      expect((bloc.state as HomeLoadedState).kcalTargetWeekday, weekday);
    }
  });

  test(
    'a load publishes macro goals and today\'s water beside the ring',
    () async {
      final store = _RecordingStore();
      final bloc = await home(
        store,
        macroGoals: _MacroGoal(carbs: 300.4, fats: 66.6, proteins: 75),
        waterMl: [250, 500],
      );

      await load(bloc);

      final snapshot = store.written.single;
      expect(
        snapshot.macros,
        const CalorieWidgetMacros(
          proteinIntakeG: 0,
          proteinGoalG: 75,
          carbsIntakeG: 0,
          carbsGoalG: 300,
          fatsIntakeG: 0,
          fatsGoalG: 67,
        ),
      );
      // 750 ml drunk; the goal is the fixture user's own water goal.
      expect(
        snapshot.water,
        const CalorieWidgetWater(intakeMl: 750, goalMl: 1900),
      );
      expect(snapshot.toJson()['water'], {'ml': 750, 'goalMl': 1900});
    },
  );

  test(
    'a day with no water logged publishes zero millilitres, not none',
    () async {
      final store = _RecordingStore();
      final bloc = await home(store);

      await load(bloc);

      expect(
        store.written.single.water,
        const CalorieWidgetWater(intakeMl: 0, goalMl: 1900),
      );
    },
  );

  group('nutrients for the widget', () {
    test('a load publishes the panel nutrients it already summed', () async {
      final store = _RecordingStore();
      final tracked = _TrackedDay(
        TrackedDayEntity(
          day: DateTime(2026, 10, 5),
          calorieGoal: 2000,
          caloriesTracked: 0,
          fibreGoal: 28,
        ),
      );
      final bloc = await home(
        store,
        breakfast: [_fibreRichIntake()],
        lunch: [_fibreRichIntake()],
        trackedDays: tracked,
      );

      await load(bloc);

      final nutrients = store.written.single.nutrients;
      expect(nutrients.map((nutrient) => nutrient.id), NutrientPanelKeys.all);
      // Both meals count: 2 x (200 g x 5 / 100) = 20 g of fibre.
      final fibre = nutrients.firstWhere((n) => n.id == 'fiber');
      expect(fibre.consumed, 20);
      expect(fibre.unit, 'g');
      expect(fibre.goal, 28, reason: 'the day\'s own goal, as in the panel');
      final sodium = nutrients.firstWhere((n) => n.id == 'sodium');
      expect(sodium.consumed, 1600);
      expect(sodium.unit, 'mg');
    });

    test('food logged in a meal of the user\'s own counts too', () async {
      final store = _RecordingStore();
      final bloc = await home(
        store,
        breakfast: [_fibreRichIntake()],
        extraMeals: [_fibreRichIntake()],
      );

      await load(bloc);

      final snapshot = store.written.single;
      expect(snapshot.consumedKcal, 400);
      expect(
        snapshot.nutrients.firstWhere((n) => n.id == 'fiber').consumed,
        20,
      );
    });

    test('the day it asks the goals of is the day the load read', () async {
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 5, 3, 59, 59);
      final tracked = _TrackedDay(null);
      final store = _RecordingStore();
      final bloc = await home(store, trackedDays: tracked);

      await load(bloc);

      expect(tracked.asked, [DateTime(2026, 10, 4)]);
    });

    test('a nutrient the person hid is not published', () async {
      final store = _RecordingStore();
      final bloc = await home(
        store,
        nutrientVisibility: {'sodium': false},
        breakfast: [_fibreRichIntake()],
      );

      await load(bloc);

      final ids = store.written.single.nutrients.map((n) => n.id);
      expect(ids, isNot(contains('sodium')));
      expect(ids, contains('fiber'));
    });

    test('without a tracked-day source the published goals are the '
        'references', () async {
      final store = _RecordingStore();
      final bloc = await home(store);

      await load(bloc);

      final fibre = store.written.single.nutrients.firstWhere(
        (n) => n.id == 'fiber',
      );
      expect(fibre.goal, isNotNull);
      expect(fibre.consumed, 0);
    });

    test('a tracked-day read that fails costs the nutrients their own '
        'goals, not the write', () async {
      final store = _RecordingStore();
      final bloc = await home(
        store,
        trackedDays: _TrackedDay(null, fails: true),
        breakfast: [_fibreRichIntake()],
      );

      await load(bloc);

      final snapshot = store.written.single;
      expect(snapshot.hasData, isTrue);
      expect(snapshot.consumedKcal, 200, reason: 'the ring is untouched');
      expect(
        snapshot.nutrients.firstWhere((n) => n.id == 'fiber').consumed,
        10,
      );
    });

    test('a load read before a clear still drops its nutrients too', () async {
      final store = _RecordingStore();
      var cleared = false;
      final bloc = await home(
        store,
        breakfast: [_fibreRichIntake()],
        duringLoad: () {
          if (cleared) return;
          cleared = true;
          unawaited(store.clear());
        },
      );

      await load(bloc);

      expect(store.written, isEmpty);
    });
  });

  test('a load that read its figures before the widget was cleared does '
      'not write them back', () async {
    // An empty-profile switch or a delete-all clearing the widget while
    // Home is still reading the outgoing profile's totals.
    final store = _RecordingStore();
    var cleared = false;
    final bloc = await home(
      store,
      duringLoad: () {
        if (cleared) return;
        cleared = true;
        unawaited(store.clear());
      },
    );

    await load(bloc);
    expect(store.written, isEmpty);
    expect(store.water, isEmpty);

    await load(bloc);
    expect(store.written, hasLength(1), reason: 'the next load still writes');
    expect(store.water, hasLength(1));
  });

  group('the water widget (#532)', () {
    test('gets the water, the goal and the logical day of the load', () async {
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 5, 3, 59);
      final store = _RecordingStore();

      await load(
        await home(store, waterMl: const [250, 500], waterGoalMl: 1800),
      );

      final water = store.water.single;
      expect(water.intakeMl, 750);
      expect(water.goalMl, 1800);
      expect(water.dayId, '2026-10-04');
      expect(water.offsetMinutes, 4 * 60);
      expect(water.usesFluidOunces, isFalse);
    });

    test('still gets the water when there is no calorie goal', () async {
      final store = _RecordingStore();

      await load(await home(store, waterMl: const [250], kcalGoal: _KcalGoal(0)));

      expect(store.written.single.hasData, isFalse);
      expect(store.water.single.intakeMl, 250);
    });

    test('a write that fails keeps neither Home nor the calorie widget from '
        'loading', () async {
      final store = _RecordingStore(waterFails: true);

      await load(await home(store));

      expect(store.water, isEmpty);
      expect(store.written, hasLength(1));
    });

    test('water tapped on it is booked by a load and then shown', () async {
      final store = _RecordingStore();
      final water = _Water([500]);
      final booking = _Booking([250, 250], water);
      final bloc = await home(store, water: water, bookQueuedWater: booking);

      await load(bloc);
      await pumpEventQueue();

      expect(store.water.last.intakeMl, 1000);
      expect(store.water.last.profileId, 'me');
      expect(booking.runs, 2, reason: 'the load it starts finds nothing more');
    });

    test('Home loads while the booking waits for the lock', () async {
      final store = _RecordingStore();
      final water = _Water([500]);
      final lock = Completer<void>();
      final booking = _Booking([250], water, lock: lock);
      final bloc = await home(store, water: water, bookQueuedWater: booking);

      await load(bloc);
      expect(store.water.single.intakeMl, 500);

      lock.complete();
      await pumpEventQueue();
      expect(store.water.last.intakeMl, 750);
    });

    test('a booking that fails does not keep Home from loading', () async {
      final store = _RecordingStore();
      final water = _Water([500]);
      final booking = _Booking([250], water, fails: true);

      await load(await home(store, water: water, bookQueuedWater: booking));
      await pumpEventQueue();

      expect(store.water.single.intakeMl, 500);
      expect(booking.runs, 1);
    });

    test('a booking that ends after Home was closed adds nothing', () async {
      final water = _Water([]);
      final lock = Completer<void>();
      final booking = _Booking([250], water, lock: lock);
      final bloc = await home(
        _RecordingStore(),
        water: water,
        bookQueuedWater: booking,
      );
      await load(bloc);
      await bloc.close();
      lock.complete();
      await pumpEventQueue();
      expect(booking.runs, 1);
    });
  });

  group('the streak widget (#533)', () {
    test('gets the streak of the logical day the load read', () async {
      // 03:59 under a 04:00 boundary is still the 4th.
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 5, 3, 59);
      final store = _RecordingStore();
      final trackedDays = _TrackedDays([
        for (final day in [3, 4])
          TrackedDayEntity(
            day: DateTime(2026, 10, day),
            calorieGoal: 2000,
            caloriesTracked: 2000,
          ),
      ]);

      await load(await home(store, trackedDays: trackedDays));

      final streak = store.streaks.single;
      expect(streak.dayId, '2026-10-04');
      expect(streak.offsetMinutes, 4 * 60);
      expect(streak.days.first, (streak: 2, counted: true));
      expect(trackedDays.end, DateTime(2026, 10, 4, 23, 59, 59));
    });

    test('is not written for a profile that is no longer active', () async {
      final store = _RecordingStore();
      final bloc = await home(
        store,
        duringLoad: store.clear,
        trackedDays: _TrackedDays(const []),
      );

      await load(bloc);

      expect(store.streaks, isEmpty);
    });

    test('a failed read keeps neither Home nor the calorie widget from '
        'loading', () async {
      final store = _RecordingStore();

      await load(await home(store, trackedDays: _TrackedDays(null)));

      expect(store.streaks, isEmpty);
      expect(store.written, hasLength(1));
    });
  });

  test('Home writes no figure for the widget while calories and macros are '
      'hidden (#1312)', () async {
    final shown = _RecordingStore();
    await load(await home(shown));
    expect(shown.written.single.goalKcal, 2000);
    expect(shown.written.single.macros, isNotNull);

    final hidden = _RecordingStore();
    await load(
      await home(
        hidden,
        showEnergyAndMacros: false,
        macroGoals: _MacroGoal(carbs: 300, fats: 67, proteins: 75),
        waterMl: [250],
        breakfast: [_fibreRichIntake()],
        trackedDays: _TrackedDays([
          TrackedDayEntity(
            day: DateTime(2026, 10, 4),
            calorieGoal: 2000,
            caloriesTracked: 2000,
          ),
        ]),
      ),
    );
    expect(hidden.streaks.single.hidden, isTrue);
    expect(hidden.streaks.single.days, isEmpty);
    final snapshot = hidden.written.single;
    expect(snapshot.figuresHidden, isTrue);
    expect(snapshot.hasData, isFalse);
    expect(snapshot.goalKcal, 0);
    // As on Home: the protein, the water and the nutrients stay.
    final json = snapshot.toJson();
    expect(json['macros'], {
      'protein': {'g': 0, 'goalG': 75},
    });
    expect(json['water'], {'ml': 250, 'goalMl': 1900});
    expect(snapshot.nutrients.map((n) => n.id), NutrientPanelKeys.all);
    expect(snapshot.nutrients.first.consumed, 10);
  });
}

class _UnusedDeleteIntakeUsecase extends Fake implements DeleteIntakeUsecase {}

class _UnusedUpdateIntakeUsecase extends Fake implements UpdateIntakeUsecase {}

class _UnusedDeleteUserActivityUsecase extends Fake implements DeleteUserActivityUsecase {}

class _UnusedAddTrackedDayUsecase extends Fake implements AddTrackedDayUsecase {}

class _UnusedUpdateUserActivityUsecase extends Fake implements UpdateUserActivityUsecase {}

class _UnusedAddWaterIntakeUsecase extends Fake implements AddWaterIntakeUsecase {}

class _UnusedDeleteWaterIntakeUsecase extends Fake implements DeleteWaterIntakeUsecase {}
