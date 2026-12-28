import 'dart:async';
import 'dart:typed_data';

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
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/data_source/water_intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_gender_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_pal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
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
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/refresh_today_goals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/set_day_boundary_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';

import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

/// A day planned ahead has a row before it starts, with the goals of the day
/// it was planned on. A goal edit rewrites the row of the logical today only,
/// so once the planned day started, Home showed the live goals and the Diary
/// the old ones.
typedef _Goals = ({double kcal, double carbs, double fat, double protein});

const _today = '2026-10-22';
const _tomorrow = '2026-10-23';

void main() {
  var boxTag = 0;

  setUpAll(registerHiveAdaptersOnce);

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await locator.reset();
  });

  /// The app at noon on the 22nd, with a 50/19/31 macro split.
  Future<_App> openApp() async {
    DayBoundaryCalc.clock = () => DateTime(2026, 10, 22, 12);
    final app = await _App.open(boxTag++);
    addTearDown(app.close);
    await app.settings.setMacroGoals(50, 19, 31);
    return app;
  }

  void expectSame(_Goals actual, _Goals expected) {
    expect(actual.kcal, closeTo(expected.kcal, 1e-9));
    expect(actual.carbs, closeTo(expected.carbs, 1e-9));
    expect(actual.fat, closeTo(expected.fat, 1e-9));
    expect(actual.protein, closeTo(expected.protein, 1e-9));
  }

  group('the app stays open into a day planned ahead', () {
    test('its row gets the macro goals Home shows', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 23));
      await app.loadHome();
      await app.saveSplit(40, 30, 30);

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 23, 8);
      final home = await app.loadHome();

      expect(home.carbs, closeTo(home.kcal * 0.4 / 4, 1e-9));
      expectSame(app.row(_tomorrow), home);
      expect(app.days.get(_tomorrow)!.caloriesTracked, 200);
    });

    test('its row gets the calorie goal Home shows', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 23));
      final planned = app.row(_tomorrow);
      await app.loadHome();
      await app.settings.setKcalAdjustment(-300);
      await app.settings.updateTrackedDay(
        await app.settings.getCurrentLogicalDay(),
      );

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 23, 8);
      final home = await app.loadHome();

      expect(home.kcal, closeTo(planned.kcal - 300, 1e-9));
      expectSame(app.row(_tomorrow), home);
    });

    test('its row gets the stored nutrient goals', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 23));
      await app.loadHome();
      final today = await app.settings.getCurrentLogicalDay();
      await app.settings.setTodayNutrientGoals(
        today,
        fibreGoal: 42,
        clearAll: true,
      );

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 23, 8);
      await app.loadHome();

      expect(app.days.get(_tomorrow)!.fibreGoal, 42);
    });

    test('also when "Day starts at" made the later date the planned '
        'one', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 21));
      await app.planDay(DateTime.utc(2026, 10, 22));
      await app.settings.setDayStartOffset(23, 0);
      await app.loadHome();
      await app.saveSplit(40, 30, 30);
      final the21st = app.row('2026-10-21');

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 22, 23);
      final home = await app.loadHome();

      expectSame(app.row(_today), home);
      expectSame(app.row('2026-10-21'), the21st);
    });

    test('the Diary reloads after the row is written, once a day', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 23));
      await app.loadHome();
      await app.saveSplit(40, 30, 30);
      expect(app.diaryReloads, isEmpty);

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 23, 8);
      final home = await app.loadHome();
      await app.loadHome();

      // The year and the day in view.
      expect(app.diaryReloads, hasLength(2));
      expect(app.diaryReloads, everyElement(closeTo(home.carbs, 1e-9)));
    });

    test('past days and days further ahead keep their goals', () async {
      final app = await openApp();
      for (final day in [21, 22, 23, 24]) {
        await app.planDay(DateTime.utc(2026, 10, day));
      }
      await app.loadHome();
      final planned = app.row('2026-10-24');
      await app.settings.setMacroGoals(40, 30, 30);

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 23, 8);
      final home = await app.loadHome();

      expectSame(app.row(_tomorrow), home);
      for (final day in ['2026-10-21', _today, '2026-10-24']) {
        expectSame(app.row(day), planned);
      }
    });

    test('a day with no row gets none', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 22));
      await app.loadHome();

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 23, 8);
      await app.loadHome();

      expect(app.days.keys, [_today]);
    });

    test('an activity planned with it is credited once', () async {
      final app = await openApp();
      final base = await app.kcalGoal.getKcalGoal();
      await app.burn(300, DateTime(2026, 10, 23, 7));
      await app.loadHome();
      await app.saveSplit(40, 30, 30);

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 23, 8);
      final home = await app.loadHome();

      expect(app.row(_tomorrow).kcal, closeTo(base + 300, 1e-9));
      expectSame(app.row(_tomorrow), home);
    });

    test('a refresh that fails leaves Home loaded, and the next load '
        'tries again', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 23));
      await app.loadHome();
      await app.saveSplit(40, 30, 30);
      app.addTrackedDay.failMacroGoals = true;

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 23, 8);
      final home = await app.loadHome();

      expect(home.carbs, closeTo(home.kcal * 0.4 / 4, 1e-9));
      expect(app.row(_tomorrow).carbs, isNot(closeTo(home.carbs, 1e-9)));

      app.addTrackedDay.failMacroGoals = false;
      expectSame(await app.loadHome(), app.row(_tomorrow));
    });

    test('Home loads while the tracked-day lock is held', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 23));
      await app.loadHome();
      await app.saveSplit(40, 30, 30);
      final release = Completer<void>();
      final held = withTrackedDayLock(() => release.future);

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 23, 8);
      final home = await app.loadHome();
      expect(app.row(_tomorrow).carbs, isNot(closeTo(home.carbs, 1e-9)));

      release.complete();
      await held;
      await pumpEventQueue(times: 200);
      expectSame(app.row(_tomorrow), home);
    });
  });

  group('the app starts on a day planned ahead', () {
    /// The app start, up to the first load of Home.
    Future<_Goals> start(_App app) async {
      await RefreshTodayGoalsUsecase(
        app.getConfig,
        app.addTrackedDay,
        app.kcalGoal,
        app.macroGoal,
      ).refreshOnAppStart(app.getTrackedDay);
      return app.loadHome();
    }

    test('its row gets the goals Home shows', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 22));
      await app.planDay(DateTime.utc(2026, 10, 23));
      await app.settings.setKcalAdjustment(-300);
      await app.settings.setMacroGoals(40, 30, 30);
      final the22nd = app.row(_today);

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 23, 8);
      final home = await start(app);

      expectSame(app.row(_tomorrow), home);
      expectSame(app.row(_today), the22nd);
      expect(app.days.keys, [_today, _tomorrow]);
    });

    test('its row gets nutrient goals when nothing else changed', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 23));
      final today = await app.settings.getCurrentLogicalDay();
      await app.settings.setTodayNutrientGoals(today, fibreGoal: 42);

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 23, 8);
      await start(app);

      expect(app.days.get(_tomorrow)!.fibreGoal, 42);
    });

    test('a row that is up to date keeps the credit an activity '
        'gave it', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 22));
      final before = app.row(_today);
      await app.burn(300, DateTime(2026, 10, 22, 11));
      final credited = app.row(_today);

      await start(app);

      expectSame(app.row(_today), credited);
      // The default 60/15/25 split of the 300 kcal, not the user's.
      expect(credited.carbs, closeTo(before.carbs + 45, 1e-9));
    });

    test('a row from an older build gets the weight goal, and keeps the '
        'credit an activity gave it', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 22));
      await app.burn(300, DateTime(2026, 10, 22, 11));
      final before = app.row(_today);
      final row = app.days.get(_today)!..weightGoal = null;
      await row.save();

      await start(app);

      expect(app.days.get(_today)!.weightGoal, isNotNull);
      expectSame(app.row(_today), before);
    });

    test('a day with no row gets none', () async {
      final app = await openApp();

      await start(app);

      expect(app.days.isEmpty, isTrue);
    });

    test('a refresh that fails does not stop the start', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 22));
      await app.settings.setMacroGoals(40, 30, 30);
      app.addTrackedDay.failMacroGoals = true;

      final home = await start(app);

      expect(home.carbs, closeTo(home.kcal * 0.4 / 4, 1e-9));
    });

    test('a goal that cannot be read does not stop the start', () async {
      final app = await openApp();
      await app.planDay(DateTime.utc(2026, 10, 22));
      final planned = app.row(_today);
      await app.db.userBox.clear();

      await RefreshTodayGoalsUsecase(
        app.getConfig,
        app.addTrackedDay,
        app.kcalGoal,
        app.macroGoal,
      ).refreshOnAppStart(app.getTrackedDay);

      expectSame(app.row(_today), planned);
    });
  });
}

/// Home and Settings on one set of in-memory boxes.
class _App {
  final Box<TrackedDayDBO> days;
  final FakeHiveDBProvider db;
  final GetConfigUsecase getConfig;
  final GetKcalGoalUsecase kcalGoal;
  final GetMacroGoalUsecase macroGoal;
  final _FailableTrackedDays addTrackedDay;
  final GetTrackedDayUsecase getTrackedDay;
  final LogUserActivityUsecase logActivity;
  final SettingsBloc settings;
  final HomeBloc home;

  /// The carbs goal of tomorrow's row each time the Diary was reloaded.
  final List<double?> diaryReloads;

  _App._(
    this.days,
    this.db,
    this.getConfig,
    this.kcalGoal,
    this.macroGoal,
    this.addTrackedDay,
    this.getTrackedDay,
    this.logActivity,
    this.settings,
    this.home,
    this.diaryReloads,
  );

  static Future<_App> open(int tag) async {
    Future<Box<T>> box<T>(String name) =>
        Hive.openBox<T>('planned_day_${name}_$tag', bytes: Uint8List(0));
    final days = await box<TrackedDayDBO>('day');
    final db = FakeHiveDBProvider(
      configBox: await box<ConfigDBO>('config'),
      intakeBox: await box<IntakeDBO>('intake'),
      userActivityBox: await box<UserActivityDBO>('activity'),
      userBox: await box<UserDBO>('user'),
      waterIntakeBox: await box<WaterIntakeDBO>('water'),
      trackedDayBox: days,
    );
    final configSource = ConfigDataSource(db);
    await configSource.initializeConfig();
    await UserDataSource(db).saveUserData(
      UserDBO(
        birthday: DateTime(1990, 6, 15),
        heightCM: 180,
        weightKG: 80,
        gender: UserGenderDBO.male,
        goal: UserWeightGoalDBO.maintainWeight,
        pal: UserPALDBO.active,
      ),
    );

    final configs = ConfigRepository(configSource);
    final users = UserRepository(UserDataSource(db));
    final activities = UserActivityRepository(UserActivityDataSource(db));
    final intakes = IntakeRepository(IntakeDataSource(db));
    final water = WaterIntakeRepository(WaterIntakeDataSource(db));
    final trackedDays = TrackedDayRepository(TrackedDayDataSource(db));
    final getConfig = GetConfigUsecase(configs);
    final addConfig = AddConfigUsecase(configs);
    final addTrackedDay = _FailableTrackedDays(trackedDays);
    final getTrackedDay = GetTrackedDayUsecase(trackedDays);
    final kcalGoal = GetKcalGoalUsecase(users, configs, activities);
    final macroGoal = GetMacroGoalUsecase(configs);

    final diaryReloads = <double?>[];
    void onReload() => diaryReloads.add(days.get(_tomorrow)?.carbsGoal);
    locator
      ..registerSingleton<DiaryBloc>(_FakeDiaryBloc(onReload))
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc(onReload));

    return _App._(
      days,
      db,
      getConfig,
      kcalGoal,
      macroGoal,
      addTrackedDay,
      getTrackedDay,
      LogUserActivityUsecase(
        AddUserActivityUsecase(activities),
        addTrackedDay,
        kcalGoal,
        macroGoal,
      ),
      SettingsBloc(
        getConfig,
        addConfig,
        addTrackedDay,
        kcalGoal,
        macroGoal,
        _UnusedSearchCache(),
        getTrackedDay,
        SetDayBoundaryUsecase(db, configSource),
      ),
      HomeBloc(
        getConfig,
        addConfig,
        GetIntakeUsecase(
          intakes,
          RecipeRepository(RecipeDataSource(db)),
          HiddenRecentDataSource(db),
        ),
        _UnusedDeleteIntake(),
        _UnusedUpdateIntake(),
        GetUserActivityUsecase(activities),
        _UnusedDeleteActivity(),
        addTrackedDay,
        kcalGoal,
        macroGoal,
        _UnusedUpdateActivity(),
        GetUserUsecase(users),
        GetWaterIntakeUsecase(water),
        _UnusedAddWater(),
        _UnusedDeleteWater(),
        calorieWidgetStore: _NoWidget(),
      ),
      diaryReloads,
    );
  }

  Future<void> close() async {
    await home.close();
    await settings.close();
  }

  /// The row a meal of 200 kcal logged on [day] leaves: created from the
  /// live goals, as `MealDetailBloc` does it.
  Future<void> planDay(DateTime day) async {
    final kcal = await kcalGoal.getKcalGoal(totalKcalActivitiesParam: 0);
    await addTrackedDay.addNewTrackedDayIfAbsent(
      day,
      kcal,
      await macroGoal.getCarbsGoal(kcal),
      await macroGoal.getFatsGoal(kcal),
      await macroGoal.getProteinsGoal(kcal),
    );
    await addTrackedDay.addDayCaloriesTracked(day, 200);
  }

  /// Settings → Macro split → Save, as `MacroSplitDialog` does it.
  Future<void> saveSplit(int carbs, int protein, int fat) async {
    await settings.setMacroGoals(
      carbs.toDouble(),
      protein.toDouble(),
      fat.toDouble(),
    );
    await settings.updateTrackedDay(await settings.getCurrentLogicalDay());
  }

  Future<void> burn(double kcal, DateTime at) => logActivity.logActivity(
    UserActivityEntity(
      'activity-$at',
      30,
      kcal,
      at,
      PhysicalActivityEntity.custom,
      userKcal: kcal,
    ),
    day: DateTime(at.year, at.month, at.day),
  );

  /// Reloads Home, waits for what the load sets off, and returns the goals
  /// Home shows.
  Future<_Goals> loadHome() async {
    home.add(const LoadItemsEvent());
    final state =
        await home.stream.firstWhere((s) => s is HomeLoadedState)
            as HomeLoadedState;
    await pumpEventQueue(times: 200);
    return (
      kcal: state.totalKcalDaily,
      carbs: state.totalCarbsGoal,
      fat: state.totalFatsGoal,
      protein: state.totalProteinsGoal,
    );
  }

  /// The goals the Diary shows: those of the stored row.
  _Goals row(String key) {
    final row = days.get(key)!;
    return (
      kcal: row.calorieGoal,
      carbs: row.carbsGoal!,
      fat: row.fatGoal!,
      protein: row.proteinGoal!,
    );
  }
}

/// Fails between the calorie and the macro goals while [failMacroGoals].
class _FailableTrackedDays extends AddTrackedDayUsecase {
  bool failMacroGoals = false;

  _FailableTrackedDays(super.trackedDayRepository);

  @override
  Future<void> updateDayMacroGoals(
    DateTime day, {
    double? carbsGoal,
    double? fatGoal,
    double? proteinGoal,
  }) async {
    if (failMacroGoals) throw StateError('disk full');
    await super.updateDayMacroGoals(
      day,
      carbsGoal: carbsGoal,
      fatGoal: fatGoal,
      proteinGoal: proteinGoal,
    );
  }
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  final void Function() _onReload;

  _FakeDiaryBloc(this._onReload);

  @override
  void add(DiaryEvent event) => _onReload();
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  final void Function() _onReload;

  _FakeCalendarDayBloc(this._onReload);

  @override
  void add(CalendarDayEvent event) => _onReload();
}

class _NoWidget extends Fake implements CalorieWidgetStore {
  @override
  int generation = 0;

  @override
  Future<void> write(
    CalorieWidgetSnapshot snapshot,
    CalorieWidgetLabels labels, {
    int? generation,
  }) async {}
}

class _UnusedSearchCache extends Fake implements RemoteSearchCacheDataSource {}

class _UnusedDeleteIntake extends Fake implements DeleteIntakeUsecase {}

class _UnusedUpdateIntake extends Fake implements UpdateIntakeUsecase {}

class _UnusedDeleteActivity extends Fake implements DeleteUserActivityUsecase {}

class _UnusedUpdateActivity extends Fake implements UpdateUserActivityUsecase {}

class _UnusedAddWater extends Fake implements AddWaterIntakeUsecase {}

class _UnusedDeleteWater extends Fake implements DeleteWaterIntakeUsecase {}
