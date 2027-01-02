import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/refresh_today_goals_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

import '../fixture/physical_activity_entity_fixtures.dart';
import 'fake_hive_db_provider.dart';
import 'hive_test_setup.dart';

/// The boxes of one profile, and everything between them and the calorie
/// goal as the app wires it, for the goal from active energy (#1756).
class ActiveEnergyHarness {
  ActiveEnergyHarness._(this._folder);

  final Directory _folder;
  late final FakeHiveDBProvider db;
  late final Box<TrackedDayDBO> days;
  late final Box<UserActivityDBO> activities;
  late final ConfigDataSource config;
  late final ConfigRepository configRepository;
  late final TrackedDayDataSource trackedDays;
  late final AddTrackedDayUsecase addTrackedDay;
  late final GetTrackedDayUsecase getTrackedDay;
  late final GetKcalGoalUsecase kcalGoal;
  late final GetMacroGoalUsecase macroGoal;
  late final RefreshTodayGoalsUsecase refreshTodayGoals;
  late final LogUserActivityUsecase logActivity;
  late final UserActivityRepository activityRepository;
  late final UserRepository userRepository;

  /// What the app takes for the current moment.
  DateTime now = DateTime(2026, 10, 14, 15);

  /// 30 years, 180 cm, 80 kg, low active, wants to lose weight: the man of
  /// the example in `docs/active-energy-goal.md`. His resting energy is 1780,
  /// his goal by the activity level 2359.
  static final UserEntity user = UserEntity(
    birthday: DateTime(
      DateTime.now().year - 30,
      DateTime.now().month,
      DateTime.now().day,
    ),
    heightCM: 180,
    weightKG: 80,
    gender: UserGenderEntity.male,
    goal: UserWeightGoalEntity.loseWeight,
    pal: UserPALEntity.lowActive,
  );

  static const activityLevelGoal = 2359.0;

  static Future<ActiveEnergyHarness> open() async {
    registerHiveAdaptersOnce();
    final folder = await Directory.systemTemp.createTemp('active_energy');
    Hive.init(folder.path);
    final harness = ActiveEnergyHarness._(folder);
    Future<Box<T>> box<T>(String name) =>
        Hive.openBox<T>('${name}_${folder.path.hashCode}', path: folder.path);
    harness
      ..days = await box<TrackedDayDBO>('days')
      ..activities = await box<UserActivityDBO>('activities')
      ..db = FakeHiveDBProvider(
        appConfigBox: await box<ConfigDBO>('app_config'),
        configBox: await box<ConfigDBO>('config'),
        userBox: await box<UserDBO>('user'),
        intakeBox: await box<IntakeDBO>('intake'),
        trackedDayBox: harness.days,
        userActivityBox: harness.activities,
      );
    await harness._wire();
    DayBoundaryCalc.clock = () => harness.now;
    return harness;
  }

  Future<void> _wire() async {
    config = ConfigDataSource(db);
    await config.initializeConfig();
    await UserDataSource(db).saveUserData(UserDBO.fromUserEntity(user));
    configRepository = ConfigRepository(config);
    trackedDays = TrackedDayDataSource(db);
    final dayRepository = TrackedDayRepository(trackedDays);
    addTrackedDay = AddTrackedDayUsecase(dayRepository);
    getTrackedDay = GetTrackedDayUsecase(dayRepository);
    activityRepository = UserActivityRepository(UserActivityDataSource(db));
    userRepository = UserRepository(UserDataSource(db));
    kcalGoal = GetKcalGoalUsecase(
      userRepository,
      configRepository,
      activityRepository,
    );
    macroGoal = GetMacroGoalUsecase(configRepository);
    refreshTodayGoals = RefreshTodayGoalsUsecase(
      GetConfigUsecase(configRepository),
      addTrackedDay,
      kcalGoal,
      macroGoal,
    );
    logActivity = LogUserActivityUsecase(
      AddUserActivityUsecase(activityRepository),
      addTrackedDay,
      kcalGoal,
      macroGoal,
      getTrackedDay: getTrackedDay,
    );
  }

  Future<void> close() async {
    DayBoundaryCalc.clock = DateTime.now;
    await Hive.close();
    await _folder.delete(recursive: true);
  }

  /// Switches the setting on with [reading] stored for the day it is now.
  Future<void> switchOn([
    ActiveEnergyReading reading = const ActiveEnergyReading.measured(650),
  ]) async {
    await config.setConfigActiveEnergyGoalEnabled(true);
    await storeReading(reading);
  }

  /// Stores [reading] as the last value read, for the day it is now.
  Future<void> storeReading(ActiveEnergyReading reading) async {
    final offset =
        (await configRepository.getConfig()).dayStartOffsetTotalMinutes;
    await configRepository.setConfigActiveEnergyOfDay(
      ActiveEnergyOfDay(
        day: DayBoundaryCalc.currentLogicalDayMinutes(offset).toParsedDay(),
        dayStartMinutes: offset,
        reading: reading,
      ),
    );
  }

  TrackedDayDBO? row(DateTime day) => days.get(day.toParsedDay());

  /// Puts a row with the goals the app would give [day] now.
  Future<TrackedDayDBO> addRow(DateTime day) async {
    final goal = await kcalGoal.getKcalGoal(day: day);
    await addTrackedDay.addNewTrackedDayIfAbsent(
      day,
      goal,
      await macroGoal.getCarbsGoal(goal),
      await macroGoal.getFatsGoal(goal),
      await macroGoal.getProteinsGoal(goal),
    );
    return row(day)!;
  }

  UserActivityEntity ride(DateTime at, {double kcal = 300}) =>
      UserActivityEntity(
        'ride-${at.microsecondsSinceEpoch}-$kcal',
        30,
        kcal,
        at,
        PhysicalActivityFixtures.moderateBicycling,
      );
}

/// Whole kcal: the equations give fractions that say nothing here.
Matcher kcal(num value) => closeTo(value, 1);
