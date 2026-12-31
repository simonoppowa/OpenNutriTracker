import 'dart:async';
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
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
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
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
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
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';

import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

/// Water logged or undone on Home only reloaded Home. Trends stays mounted
/// and follows the Diary, so its water card kept the old total until
/// something else reloaded the Diary. The real Home and Trends run here on
/// the same boxes.
void main() {
  var boxTag = 0;
  late _App app;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    app = await _App.open(boxTag++);
    await app.openTrends();
  });

  tearDown(() async {
    await app.close();
    await locator.reset();
  });

  test('a glass added on Home reaches Trends', () async {
    await app.home.addWaterIntake(250);
    await app.settle();

    expect(app.trendsWater, {app.dayOfLastGlass: 250});
    expect(app.homeWater, 250);
  });

  test('undo takes the last glass off Trends', () async {
    await app.home.addWaterIntake(250);
    await app.home.addWaterIntake(400);
    await app.settle();

    expect(await app.home.undoLastWaterIntake(), isTrue);
    await app.settle();

    expect(app.trendsWater, {app.dayOfLastGlass: 250});
    expect(app.homeWater, 250);
  });

  test('undoing the only glass leaves no water on Trends', () async {
    await app.home.addWaterIntake(250);
    await app.settle();
    expect(app.trendsWater, {app.dayOfLastGlass: 250});

    expect(await app.home.undoLastWaterIntake(), isTrue);
    await app.settle();

    expect(app.trendsWater, isEmpty);
    expect(app.homeWater, 0);
  });

  test('each of several quick glasses reloads once, and Trends ends on the '
      'full total', () async {
    await app.home.addWaterIntake(100);
    await app.home.addWaterIntake(200);
    await app.home.addWaterIntake(300);
    await app.settle();

    expect(app.trendsWater, {app.dayOfLastGlass: 600});
    expect(app.reloads, [
      for (var glass = 0; glass < 3; glass++) ...['diary', 'day', 'trends'],
    ]);
  });

  test('before the day start, Trends shows the glass on the day before, as '
      'Home counts it', () async {
    // 23:59, so that all but the last minute of a day is before it. Home has
    // no way to pick a day: this is how its water lands on another date.
    await app.config.setConfigDayStartOffset(23, 59);

    await app.home.addWaterIntake(250);
    await app.settle();

    expect(app.trendsWater, {
      DayBoundaryCalc.logicalDayOfMinutes(
        app.water.values.single.dateTime,
        23 * 60 + 59,
      ): 250,
    });
    expect(app.homeWater, 250);
  });

  group('nothing reloads', () {
    test('before the glass is stored', () async {
      final storing = app.addWater.gate = Completer<void>();
      final adding = app.home.addWaterIntake(250);
      await app.settle();
      expect(app.reloads, isEmpty);

      storing.complete();
      await adding;
      await app.settle();
      expect(app.trendsWater, {app.dayOfLastGlass: 250});
    });

    test('before the undo is stored', () async {
      await app.home.addWaterIntake(250);
      await app.settle();
      expect(app.trendsWater, {app.dayOfLastGlass: 250});
      app.reloads.clear();

      final storing = app.deleteWater.gate = Completer<void>();
      final undoing = app.home.undoLastWaterIntake();
      await app.settle();
      expect(app.reloads, isEmpty);

      storing.complete();
      expect(await undoing, isTrue);
      await app.settle();
      expect(app.trendsWater, isEmpty);
    });

    test('when the glass could not be stored', () async {
      app.addWater.fails = true;

      await expectLater(app.home.addWaterIntake(250), throwsStateError);
      await app.settle();

      expect(app.reloads, isEmpty);
      // The next one is not held up by the failed one.
      app.addWater.fails = false;
      await app.home.addWaterIntake(300);
      await app.settle();
      expect(app.trendsWater, {app.dayOfLastGlass: 300});
    });

    test('when the undo could not be stored', () async {
      await app.home.addWaterIntake(250);
      await app.settle();
      app.reloads.clear();
      app.deleteWater.fails = true;

      await expectLater(app.home.undoLastWaterIntake(), throwsStateError);
      await app.settle();

      expect(app.reloads, isEmpty);
      expect(app.trendsWater, {app.dayOfLastGlass: 250});
    });

    test('for an empty glass or an undo with nothing to undo', () async {
      await app.home.addWaterIntake(0);
      expect(await app.home.undoLastWaterIntake(), isFalse);
      await app.settle();

      expect(app.reloads, isEmpty);
    });

    test('for a glass a profile switch overtook, and it is in neither '
        'profile', () async {
      final outgoing = app.water;
      final finish = Completer<void>();
      final switching = app.switchProfile(finish.future);
      final adding = app.home.addWaterIntake(250);

      finish.complete();
      await switching;
      await adding;
      await app.settle();

      expect(app.reloads, isEmpty);
      expect(outgoing.values, isEmpty);
      expect(app.water.values, isEmpty);
    });

    test('for an undo a profile switch overtook, and both profiles keep '
        'their water', () async {
      await app.home.addWaterIntake(250);
      await app.settle();
      app.reloads.clear();
      final outgoing = app.water;
      final incoming = app.otherWater;
      await incoming.put(
        'theirs',
        WaterIntakeDBO(id: 'theirs', dateTime: DateTime.now(), amountMl: 500),
      );
      final finish = Completer<void>();
      final switching = app.switchProfile(finish.future);
      final undoing = app.home.undoLastWaterIntake();

      finish.complete();
      await switching;
      expect(await undoing, isFalse);
      await app.settle();

      expect(app.reloads, isEmpty);
      expect(outgoing.values.single.amountMl, 250);
      expect(incoming.keys, ['theirs']);
    });
  });
}

/// Home and Trends on one set of in-memory boxes, with a second profile's
/// water box to switch to.
class _App {
  final _Db db;
  final Box<WaterIntakeDBO> otherWater;
  final ConfigDataSource config;
  final _GatedAddWater addWater;
  final _GatedDeleteWater deleteWater;
  final HomeBloc home;
  final TrendsBloc trends;

  /// The reloads asked for, in order.
  final List<String> reloads;

  _App._(
    this.db,
    this.otherWater,
    this.config,
    this.addWater,
    this.deleteWater,
    this.home,
    this.trends,
    this.reloads,
  );

  static Future<_App> open(int tag) async {
    Future<Box<T>> box<T>(String name) =>
        Hive.openBox<T>('water_reload_${name}_$tag', bytes: Uint8List(0));
    final db = _Db(
      await box<WaterIntakeDBO>('water'),
      configBox: await box<ConfigDBO>('config'),
      intakeBox: await box<IntakeDBO>('intake'),
      userActivityBox: await box<UserActivityDBO>('activity'),
      userBox: await box<UserDBO>('user'),
      trackedDayBox: await box<TrackedDayDBO>('day'),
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
    final trackedDays = TrackedDayRepository(TrackedDayDataSource(db));
    final water = WaterIntakeRepository(WaterIntakeDataSource(db));
    final getConfig = GetConfigUsecase(configs);
    final getUser = GetUserUsecase(users);
    final getWater = GetWaterIntakeUsecase(water);
    final addWater = _GatedAddWater(water);
    final deleteWater = _GatedDeleteWater(water);

    final reloads = <String>[];
    final trends = _RecordedTrends(
      reloads,
      GetTrackedDayUsecase(trackedDays),
      _NoWeight(),
      getUser,
      getConfig,
      getWater,
    );
    locator
      ..registerSingleton<DiaryBloc>(_FakeDiaryBloc(reloads))
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc(reloads))
      ..registerSingleton<TrendsBloc>(trends);

    return _App._(
      db,
      await box<WaterIntakeDBO>('other_water'),
      configSource,
      addWater,
      deleteWater,
      HomeBloc(
        getConfig,
        AddConfigUsecase(configs),
        GetIntakeUsecase(
          IntakeRepository(IntakeDataSource(db)),
          RecipeRepository(RecipeDataSource(db)),
          HiddenRecentDataSource(db),
        ),
        _UnusedDeleteIntake(),
        _UnusedUpdateIntake(),
        GetUserActivityUsecase(activities),
        _UnusedDeleteActivity(),
        AddTrackedDayUsecase(trackedDays),
        GetKcalGoalUsecase(users, configs, activities),
        GetMacroGoalUsecase(configs),
        _UnusedUpdateActivity(),
        getUser,
        getWater,
        addWater,
        deleteWater,
        calorieWidgetStore: _NoWidget(),
      ),
      trends,
      reloads,
    );
  }

  Future<void> close() async {
    await home.close();
    await trends.close();
  }

  /// Trends as it is once its tab was built: loaded, without water.
  Future<void> openTrends() async {
    trends.add(const LoadTrendsEvent());
    await settle();
    expect(trendsWater, isEmpty);
  }

  Future<void> settle() => pumpEventQueue(times: 200);

  /// What a switch does to the water box, under the lock it does it under.
  /// Ends once [finish] does.
  Future<void> switchProfile(Future<void> finish) =>
      withProfileSwitchLock(() async {
        db.water = otherWater;
        await finish;
      });

  Box<WaterIntakeDBO> get water => db.water;

  Map<DateTime, int> get trendsWater =>
      (trends.state as TrendsLoaded).waterByDay;

  int get homeWater => (home.state as HomeLoadedState).waterMlToday;

  DateTime get dayOfLastGlass =>
      DayBoundaryCalc.logicalDayOfMinutes(water.values.last.dateTime, 0);
}

class _Db extends FakeHiveDBProvider {
  Box<WaterIntakeDBO> water;

  _Db(
    this.water, {
    super.configBox,
    super.intakeBox,
    super.userActivityBox,
    super.userBox,
    super.trackedDayBox,
  });

  @override
  Box<WaterIntakeDBO> get waterIntakeBox => water;
}

/// Holds the write until [gate] completes, or fails it.
class _GatedAddWater extends AddWaterIntakeUsecase {
  Completer<void>? gate;
  bool fails = false;

  _GatedAddWater(super.waterIntakeRepository);

  @override
  Future<void> addEntry(WaterIntakeEntity entry) async {
    await gate?.future;
    if (fails) throw StateError('disk full');
    await super.addEntry(entry);
  }
}

class _GatedDeleteWater extends DeleteWaterIntakeUsecase {
  Completer<void>? gate;
  bool fails = false;

  _GatedDeleteWater(super.waterIntakeRepository);

  @override
  Future<void> deleteEntry(String id) async {
    await gate?.future;
    if (fails) throw StateError('disk full');
    await super.deleteEntry(id);
  }
}

class _RecordedTrends extends TrendsBloc {
  final List<String> _reloads;

  _RecordedTrends(
    this._reloads,
    super.getTrackedDayUsecase,
    super.getWeightLogUsecase,
    super.getUserUsecase,
    super.getConfigUsecase,
    super.getWaterIntakeUsecase,
  );

  @override
  void add(TrendsEvent event) {
    if (event is RefreshTrendsEvent) _reloads.add('trends');
    super.add(event);
  }
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  final List<String> _reloads;

  _FakeDiaryBloc(this._reloads);

  @override
  void add(DiaryEvent event) => _reloads.add('diary');
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  final List<String> _reloads;

  _FakeCalendarDayBloc(this._reloads);

  @override
  void add(CalendarDayEvent event) => _reloads.add('day');
}

class _NoWeight extends Fake implements GetWeightLogUsecase {
  @override
  Future<List<WeightLogEntity>> getAllEntries() async => [];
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

class _UnusedDeleteIntake extends Fake implements DeleteIntakeUsecase {}

class _UnusedUpdateIntake extends Fake implements UpdateIntakeUsecase {}

class _UnusedDeleteActivity extends Fake implements DeleteUserActivityUsecase {}

class _UnusedUpdateActivity extends Fake implements UpdateUserActivityUsecase {}
