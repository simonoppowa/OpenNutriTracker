import 'dart:typed_data';

import 'package:flutter/widgets.dart';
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
import 'package:opennutritracker/core/domain/usecase/add_custom_activity_template_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activities_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_activity_templates_usecase.dart';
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
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';

import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

/// Home splits the whole calorie goal by the user's macro split, but the
/// stored day the Diary shows got the energy of an activity in the default
/// 60/25/15 split. After the split was saved once more, taking an activity
/// off again could even leave a negative goal.
typedef _Goals = ({double kcal, double carbs, double fat, double protein});

final _today = DateTime(2026, 10, 22);
final _yesterday = DateTime(2026, 10, 21);

void main() {
  var boxTag = 0;

  setUpAll(registerHiveAdaptersOnce);

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await locator.reset();
  });

  /// The app at noon on the 22nd, with a meal logged on that day.
  Future<_App> openApp({(int, int, int)? split}) async {
    DayBoundaryCalc.clock = () => DateTime(2026, 10, 22, 12);
    final app = await _App.open(boxTag++);
    addTearDown(app.close);
    if (split != null) await app.setSplit(split);
    await app.startDay(_today);
    return app;
  }

  void expectSame(_Goals actual, _Goals expected) {
    expect(actual.kcal, closeTo(expected.kcal, 1e-9));
    expect(actual.carbs, closeTo(expected.carbs, 1e-9));
    expect(actual.fat, closeTo(expected.fat, 1e-9));
    expect(actual.protein, closeTo(expected.protein, 1e-9));
  }

  /// [goals] are [split], in carbs, protein and fat, of their calories.
  void expectSplit(_Goals goals, (int, int, int) split) {
    expect(goals.carbs, closeTo(goals.kcal * split.$1 / 100 / 4, 1e-9));
    expect(goals.protein, closeTo(goals.kcal * split.$2 / 100 / 4, 1e-9));
    expect(goals.fat, closeTo(goals.kcal * split.$3 / 100 / 9, 1e-9));
  }

  const lowCarb = (5, 20, 75);

  for (final (name, split) in [
    ('the default split', null),
    ('a low-carb split', lowCarb),
    ('a 33/33/34 split', (33, 33, 34)),
  ]) {
    group('with $name', () {
      test('Home and the Diary show the same goals after an activity, and '
          'deleting it gives back the ones from before', () async {
        final app = await openApp(split: split);
        final before = app.row(_today);

        final run = await app.burn(500, _today);
        expect(app.row(_today).kcal, closeTo(before.kcal + 500, 1e-9));
        expectSame(app.row(_today), await app.loadHome());
        expectSplit(app.row(_today), split ?? (60, 15, 25));

        await app.home.deleteUserActivityItem(run);
        expectSame(app.row(_today), before);
        expectSame(app.row(_today), await app.loadHome());
      });

      test('several activities with odd energies come off in any order '
          'without a trace', () async {
        final app = await openApp(split: split);
        final before = app.row(_today);
        final runs = [
          for (final kcal in [123.456, 0.1, 777.7, 33.333333, 2 / 3])
            await app.burn(kcal, _today),
        ];
        expectSame(app.row(_today), await app.loadHome());

        for (final i in [3, 0, 4, 1, 2]) {
          await app.home.deleteUserActivityItem(runs[i]);
        }
        expectSame(app.row(_today), before);
      });
    });
  }

  test('saving the split again leaves no negative goal behind when the '
      'activity is deleted', () async {
    final app = await openApp(split: lowCarb);
    final before = app.row(_today);
    final run = await app.burn(500, _today);
    await app.saveSplit(lowCarb);

    await app.home.deleteUserActivityItem(run);

    expectSame(app.row(_today), before);
    expectSame(app.row(_today), await app.loadHome());
  });

  test('a split changed between adding and deleting ends at the new split '
      'of the goal without the activity', () async {
    final app = await openApp(split: lowCarb);
    final before = app.row(_today);
    final run = await app.burn(500, _today);
    await app.saveSplit((50, 30, 20));
    expectSame(app.row(_today), await app.loadHome());

    await app.home.deleteUserActivityItem(run);

    expect(app.row(_today).kcal, closeTo(before.kcal, 1e-9));
    expectSplit(app.row(_today), (50, 30, 20));
    expectSame(app.row(_today), await app.loadHome());
  });

  test(
    'editing an activity on Home, up and down, keeps both the same',
    () async {
      final app = await openApp(split: lowCarb);
      final before = app.row(_today);
      final run = await app.burn(500, _today);

      await app.home.updateUserActivityItem(run, 800);
      expect(app.row(_today).kcal, closeTo(before.kcal + 800, 1e-9));
      expectSame(app.row(_today), await app.loadHome());

      await app.home.updateUserActivityItem(run, 90);
      expect(app.row(_today).kcal, closeTo(before.kcal + 90, 1e-9));
      expectSame(app.row(_today), await app.loadHome());

      await app.home.deleteUserActivityItem(run);
      expectSame(app.row(_today), before);
    },
  );

  test('adding on the activity screen and copying go by the split', () async {
    final app = await openApp(split: lowCarb);
    final before = app.row(_today);

    await app.detail.persistActivity(
      '200',
      200,
      PhysicalActivityEntity.custom,
      _today,
    );
    final added = (await app.activitiesOn(_today)).single;
    expect(app.row(_today).kcal, closeTo(before.kcal + 200, 1e-9));
    expectSame(app.row(_today), await app.loadHome());

    await app.detail.copyActivities([added, added], _today);
    expect(app.row(_today).kcal, closeTo(before.kcal + 600, 1e-9));
    expectSame(app.row(_today), await app.loadHome());

    for (final activity in await app.activitiesOn(_today)) {
      await app.home.deleteUserActivityItem(activity);
    }
    expectSame(app.row(_today), before);
  });

  group('on a past day', () {
    test('an activity goes by the split of that day, whatever the split is '
        'now', () async {
      final app = await openApp(split: lowCarb);
      await app.startDay(_yesterday);
      final before = app.row(_yesterday);
      await app.setSplit((50, 30, 20));

      final run = await app.burn(500, _yesterday);
      expect(app.row(_yesterday).kcal, closeTo(before.kcal + 500, 1e-9));
      expectSplit(app.row(_yesterday), lowCarb);

      await app.diary.updateUserActivityItem(run, 700, _yesterday);
      expect(app.row(_yesterday).kcal, closeTo(before.kcal + 700, 1e-9));
      expectSplit(app.row(_yesterday), lowCarb);

      await app.diary.deleteUserActivityItem(_Context(), run, _yesterday);
      expectSame(app.row(_yesterday), before);
    });

    test('an activity an older build credited by the default split comes '
        'off as it went on', () async {
      final app = await openApp(split: lowCarb);
      await app.startDay(_yesterday);
      final before = app.row(_yesterday);
      final old = await app.creditedByOlderBuild(500, _yesterday);
      final credited = app.row(_yesterday);

      final run = await app.burn(300, _yesterday);
      await app.diary.deleteUserActivityItem(_Context(), run, _yesterday);
      expectSame(app.row(_yesterday), credited);

      await app.diary.deleteUserActivityItem(_Context(), old, _yesterday);
      expectSame(app.row(_yesterday), before);
    });

    test('a move of the day boundary takes an activity along by the split '
        'of the day', () async {
      final app = await openApp(split: lowCarb);
      await app.startDay(_yesterday);
      final yesterday = app.row(_yesterday);
      final today = app.row(_today);
      await app.burn(500, _today, at: DateTime(2026, 10, 22, 2));

      await moveDayBoundary(app.db, ConfigDataSource(app.db), 4, 0);

      expectSame(app.row(_today), today);
      expect(app.row(_yesterday).kcal, closeTo(yesterday.kcal + 500, 1e-9));
      expectSplit(app.row(_yesterday), lowCarb);

      await moveDayBoundary(app.db, ConfigDataSource(app.db), 0, 0);
      expectSame(app.row(_yesterday), yesterday);
      expectSplit(app.row(_today), lowCarb);
    });

    test('a day the boundary move creates gets the split of its '
        'neighbour', () async {
      final app = await openApp(split: lowCarb);
      final before = app.row(_today);
      await app.burn(500, _today, at: DateTime(2026, 10, 22, 2));

      await moveDayBoundary(app.db, ConfigDataSource(app.db), 4, 0);

      expectSame(app.row(_today), before);
      expect(app.row(_yesterday).kcal, closeTo(before.kcal + 500, 1e-9));
      expectSplit(app.row(_yesterday), lowCarb);
    });
  });

  group('goals that are not a split of the calorie goal', () {
    test('keep moving by the default split, and come back exactly', () async {
      final app = await openApp(split: lowCarb);
      final row = app.days.get('2026-10-22')!
        ..carbsGoal = 180
        ..fatGoal = 61
        ..proteinGoal = 133;
      await row.save();
      final before = app.row(_today);

      final run = await app.burn(500, _today);
      expect(app.row(_today).carbs, closeTo(180 + 75, 1e-9));
      expect(app.row(_today).fat, closeTo(61 + 500 * 0.25 / 9, 1e-9));
      expect(app.row(_today).protein, closeTo(133 + 18.75, 1e-9));

      await app.home.deleteUserActivityItem(run);
      expectSame(app.row(_today), before);
    });

    test('never become negative', () async {
      final app = await openApp(split: lowCarb);
      final run = await app.burn(500, _today);
      final row = app.days.get('2026-10-22')!..carbsGoal = 20;
      await row.save();

      await app.home.deleteUserActivityItem(run);

      final goals = app.row(_today);
      expect(goals.carbs, inInclusiveRange(1, 20));
      expect(goals.fat, greaterThan(0));
      expect(goals.protein, greaterThan(0));
    });

    test('a day without macro goals ends at none', () async {
      final app = await openApp(split: lowCarb);
      final row = app.days.get('2026-10-22')!
        ..carbsGoal = null
        ..fatGoal = null
        ..proteinGoal = null;
      await row.save();

      final run = await app.burn(500, _today);
      await app.home.deleteUserActivityItem(run);

      expect(app.row(_today).carbs, closeTo(0, 1e-9));
      expect(app.row(_today).fat, closeTo(0, 1e-9));
      expect(app.row(_today).protein, closeTo(0, 1e-9));
    });
  });

  test('a calorie goal adjusted by hand is split the same way', () async {
    final app = await openApp(split: lowCarb);
    final run = await app.burn(500, _today);
    await app.settings.setKcalAdjustment(-350);
    await app.settings.updateTrackedDay(_today);
    expectSame(app.row(_today), await app.loadHome());

    await app.home.deleteUserActivityItem(run);

    expectSplit(app.row(_today), lowCarb);
    expectSame(app.row(_today), await app.loadHome());
  });

  group('the app start', () {
    test('brings a day an older build credited in line with Home', () async {
      final app = await openApp(split: lowCarb);
      final before = app.row(_today);
      final run = await app.creditedByOlderBuild(500, _today);

      await app.start();
      expectSame(app.row(_today), await app.loadHome());

      await app.home.deleteUserActivityItem(run);
      expectSame(app.row(_today), before);
    });

    test('leaves past days alone', () async {
      final app = await openApp(split: lowCarb);
      await app.startDay(_yesterday);
      await app.creditedByOlderBuild(500, _yesterday);
      final before = app.row(_yesterday);

      await app.start();

      expectSame(app.row(_yesterday), before);
    });
  });

  test(
    'a macro write that fails can be made up for by the next app start',
    () async {
      final app = await openApp(split: lowCarb);
      app.addTrackedDay.failMacroGoals = true;
      await expectLater(app.burn(500, _today), throwsStateError);
      app.addTrackedDay.failMacroGoals = false;

      await app.start();

      expectSame(app.row(_today), await app.loadHome());
    },
  );
}

/// Home, the Diary, Settings and the activity screen on one set of
/// in-memory boxes.
class _App {
  final Box<TrackedDayDBO> days;
  final FakeHiveDBProvider db;
  final UserActivityRepository _activities;
  final GetConfigUsecase _getConfig;
  final GetKcalGoalUsecase _kcalGoal;
  final GetMacroGoalUsecase _macroGoal;
  final _FailableTrackedDays addTrackedDay;
  final GetTrackedDayUsecase _getTrackedDay;
  final LogUserActivityUsecase _logActivity;
  final SettingsBloc settings;
  final HomeBloc home;
  final CalendarDayBloc diary;
  final ActivityDetailBloc detail;

  _App._(
    this.days,
    this.db,
    this._activities,
    this._getConfig,
    this._kcalGoal,
    this._macroGoal,
    this.addTrackedDay,
    this._getTrackedDay,
    this._logActivity,
    this.settings,
    this.home,
    this.diary,
    this.detail,
  );

  static Future<_App> open(int tag) async {
    Future<Box<T>> box<T>(String name) =>
        Hive.openBox<T>('activity_macros_${name}_$tag', bytes: Uint8List(0));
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
    final getUser = GetUserUsecase(users);
    final getIntake = GetIntakeUsecase(
      intakes,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    final getActivity = GetUserActivityUsecase(activities);
    final updateActivity = UpdateUserActivityUsecase(activities, getUser);
    final deleteActivity = DeleteUserActivityUsecase(activities, configs);

    locator
      ..registerSingleton<DiaryBloc>(_FakeDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc());

    return _App._(
      days,
      db,
      activities,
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
        getIntake,
        _UnusedDeleteIntake(),
        _UnusedUpdateIntake(),
        getActivity,
        deleteActivity,
        addTrackedDay,
        kcalGoal,
        macroGoal,
        updateActivity,
        getUser,
        GetWaterIntakeUsecase(water),
        _UnusedAddWater(),
        _UnusedDeleteWater(),
        calorieWidgetStore: _NoWidget(),
      ),
      CalendarDayBloc(
        getActivity,
        getIntake,
        _UnusedDeleteIntake(),
        deleteActivity,
        getTrackedDay,
        addTrackedDay,
        _UnusedUpdateIntake(),
        updateActivity,
        getConfig,
        addConfig,
      ),
      ActivityDetailBloc(
        getUser,
        AddUserActivityUsecase(activities),
        addTrackedDay,
        kcalGoal,
        macroGoal,
        _UnusedAddTemplate(),
        _UnusedGetTemplates(),
        addUserActivities: AddUserActivitiesUsecase(activities),
        getTrackedDay: getTrackedDay,
        deleteUserActivity: deleteActivity,
      ),
    );
  }

  Future<void> close() async {
    await home.close();
    await settings.close();
    await diary.close();
    await detail.close();
  }

  /// Creates the row of [day] from the live goals, as a meal logged on it
  /// does.
  Future<void> startDay(DateTime day) async {
    final kcal = await _kcalGoal.getKcalGoal(totalKcalActivitiesParam: 0);
    await addTrackedDay.addNewTrackedDayIfAbsent(
      day,
      kcal,
      await _macroGoal.getCarbsGoal(kcal),
      await _macroGoal.getFatsGoal(kcal),
      await _macroGoal.getProteinsGoal(kcal),
    );
  }

  /// Carbs, protein and fat, without a change to any day.
  Future<void> setSplit((int, int, int) split) => settings.setMacroGoals(
    split.$1.toDouble(),
    split.$2.toDouble(),
    split.$3.toDouble(),
  );

  /// Settings → Macro split → Save, as `MacroSplitDialog` does it.
  Future<void> saveSplit((int, int, int) split) async {
    await setSplit(split);
    await settings.updateTrackedDay(await settings.getCurrentLogicalDay());
  }

  UserActivityEntity _activity(double kcal, DateTime at) => UserActivityEntity(
    'activity-${_nextId++}',
    0,
    kcal,
    at,
    PhysicalActivityEntity.custom,
    userKcal: kcal,
  );
  var _nextId = 0;

  Future<UserActivityEntity> burn(
    double kcal,
    DateTime day, {
    DateTime? at,
  }) async {
    final activity = _activity(kcal, at ?? day.add(const Duration(hours: 10)));
    await _logActivity.logActivity(activity, day: day);
    return activity;
  }

  /// An activity with the credit builds before this fix gave it.
  Future<UserActivityEntity> creditedByOlderBuild(
    double kcal,
    DateTime day,
  ) async {
    final activity = _activity(kcal, day.add(const Duration(hours: 10)));
    await _activities.addUserActivity(activity);
    final row = days.values.singleWhere((row) => row.day == day);
    row
      ..calorieGoal += kcal
      ..carbsGoal = row.carbsGoal! + MacroCalc.getTotalCarbsGoal(kcal)
      ..fatGoal = row.fatGoal! + MacroCalc.getTotalFatsGoal(kcal)
      ..proteinGoal = row.proteinGoal! + MacroCalc.getTotalProteinsGoal(kcal);
    await row.save();
    return activity;
  }

  Future<List<UserActivityEntity>> activitiesOn(DateTime day) =>
      GetUserActivityUsecase(_activities).getUserActivityByDay(day);

  Future<void> start() => RefreshTodayGoalsUsecase(
    _getConfig,
    addTrackedDay,
    _kcalGoal,
    _macroGoal,
  ).refreshOnAppStart(_getTrackedDay);

  /// Reloads Home and returns the goals it shows.
  Future<_Goals> loadHome() async {
    await pumpEventQueue(times: 200);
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
  _Goals row(DateTime day) {
    final row = days.values.singleWhere((row) => row.day == day);
    return (
      kcal: row.calorieGoal,
      carbs: row.carbsGoal!,
      fat: row.fatGoal!,
      protein: row.proteinGoal!,
    );
  }
}

/// Fails on the macro goals, after the calorie goal is stored, while
/// [failMacroGoals].
class _FailableTrackedDays extends AddTrackedDayUsecase {
  bool failMacroGoals = false;

  _FailableTrackedDays(super.trackedDayRepository);

  @override
  Future<void> increaseDayMacroGoals(
    DateTime day, {
    double? carbsAmount,
    double? fatAmount,
    double? proteinAmount,
  }) async {
    if (failMacroGoals) throw StateError('disk full');
    await super.increaseDayMacroGoals(
      day,
      carbsAmount: carbsAmount,
      fatAmount: fatAmount,
      proteinAmount: proteinAmount,
    );
  }
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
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

class _Context extends Fake implements BuildContext {}

class _UnusedSearchCache extends Fake implements RemoteSearchCacheDataSource {}

class _UnusedDeleteIntake extends Fake implements DeleteIntakeUsecase {}

class _UnusedUpdateIntake extends Fake implements UpdateIntakeUsecase {}

class _UnusedAddWater extends Fake implements AddWaterIntakeUsecase {}

class _UnusedDeleteWater extends Fake implements DeleteWaterIntakeUsecase {}

class _UnusedAddTemplate extends Fake
    implements AddCustomActivityTemplateUsecase {}

class _UnusedGetTemplates extends Fake
    implements GetCustomActivityTemplatesUsecase {}
