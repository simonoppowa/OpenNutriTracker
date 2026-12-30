import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/kcal_schedule_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';

import '../fixture/user_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Writes a row the way a build before #548 did: without field 20.
class _LegacyTrackedDayAdapter extends TypeAdapter<TrackedDayDBO> {
  @override
  final typeId = 9;

  @override
  TrackedDayDBO read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, TrackedDayDBO obj) => writer
    ..writeByte(3)
    ..writeByte(0)
    ..write(obj.day)
    ..writeByte(1)
    ..write(obj.calorieGoal)
    ..writeByte(2)
    ..write(obj.caloriesTracked);
}

class _FakeGetKcalGoalUsecase extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async => 1500;
}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(false, false, false, AppThemeEntity.system);
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  @override
  Future<void> updateDaysWithKcalTargets(KcalScheduleEntity previous) async {}
}

class _FakeTrendsBloc extends Fake implements TrendsBloc {
  @override
  TrendsState get state => const TrendsInitial();

  @override
  void add(TrendsEvent event) {}
}

UserEntity _user(UserWeightGoalEntity goal, {double? weeklyWeightGoalKg}) {
  final base = UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
  return UserEntity(
    birthday: base.birthday,
    heightCM: base.heightCM,
    weightKG: base.weightKG,
    gender: base.gender,
    goal: goal,
    pal: base.pal,
    weeklyWeightGoalKg: weeklyWeightGoalKg,
  );
}

void main() {
  late Directory dir;
  late Box<TrackedDayDBO> days;
  late Box<UserDBO> users;
  late Box<ConfigDBO> configs;
  late TrackedDayDataSource dataSource;
  late AddTrackedDayUsecase addTrackedDay;
  late AddUserUsecase addUser;

  final past = DateTime(2026, 8, 20);
  final next = DateTime(2026, 8, 21);

  void wire() {
    final db = FakeHiveDBProvider(
      trackedDayBox: days,
      userBox: users,
      configBox: configs,
    );
    dataSource = TrackedDayDataSource(db);
    addTrackedDay = AddTrackedDayUsecase(TrackedDayRepository(dataSource));
    addUser = AddUserUsecase(UserRepository(UserDataSource(db)));
  }

  Future<UserWeightGoalEntity?> goalOf(DateTime day) async =>
      TrackedDayEntity.fromTrackedDayDBO(
        (await dataSource.getTrackedDay(day))!,
      ).weightGoal;

  setUp(() async {
    registerHiveAdaptersOnce();
    dir = await Directory.systemTemp.createTemp('day_weight_goal_');
    Hive.init(dir.path);
    days = await Hive.openBox<TrackedDayDBO>('days');
    users = await Hive.openBox<UserDBO>('users');
    configs = await Hive.openBox<ConfigDBO>('configs');
    await configs.put('ConfigKey', ConfigDBO.empty());
    wire();
  });

  tearDown(() async {
    await locator.reset();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test(
    'a new day stores the goal it is tracked under, across a restart',
    () async {
      await addUser.addUser(_user(UserWeightGoalEntity.gainWeight));
      expect(
        await addTrackedDay.addNewTrackedDayIfAbsent(past, 2500, 1, 1, 1),
        isTrue,
      );
      await addTrackedDay.addNewTrackedDay(next, 2500, 1, 1, 1);

      await days.close();
      days = await Hive.openBox<TrackedDayDBO>('days');
      wire();

      expect(await goalOf(past), UserWeightGoalEntity.gainWeight);
      expect(await goalOf(next), UserWeightGoalEntity.gainWeight);
    },
  );

  test('changing the goal in the profile moves today, not past days', () async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    await addUser.addUser(_user(UserWeightGoalEntity.gainWeight));
    for (final day in [yesterday, today]) {
      await addTrackedDay.addNewTrackedDayIfAbsent(day, 2500, 1, 1, 1);
    }

    locator.registerSingleton<HomeBloc>(_FakeHomeBloc());
    locator.registerSingleton<DiaryBloc>(_FakeDiaryBloc());
    locator.registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc());
    locator.registerSingleton<TrendsBloc>(_FakeTrendsBloc());
    locator.registerSingleton<SettingsBloc>(_FakeSettingsBloc());
    final userSource = UserDataSource(
      FakeHiveDBProvider(trackedDayBox: days, userBox: users),
    );
    final bloc = ProfileBloc(
      GetUserUsecase(UserRepository(userSource)),
      addUser,
      addTrackedDay,
      _FakeGetConfigUsecase(),
      _FakeGetKcalGoalUsecase(),
      GetMacroGoalUsecase(
        ConfigRepository(
          ConfigDataSource(FakeHiveDBProvider(configBox: configs)),
        ),
      ),
    );
    addTearDown(bloc.close);
    await bloc.updateUser(_user(UserWeightGoalEntity.loseWeight));

    expect(await goalOf(yesterday), UserWeightGoalEntity.gainWeight);
    expect(await goalOf(today), UserWeightGoalEntity.loseWeight);
    expect((await dataSource.getTrackedDay(yesterday))!.calorieGoal, 2500);
    expect((await dataSource.getTrackedDay(today))!.calorieGoal, 1500);
  });

  // The weekly rate replaces the goal in the calorie target, so a day is
  // rated by the direction it was really tracked in.
  for (final (rate, expected) in [
    (0.5, UserWeightGoalEntity.gainWeight),
    (0.0, UserWeightGoalEntity.maintainWeight),
    (-0.5, UserWeightGoalEntity.loseWeight),
  ]) {
    test('a weekly rate of $rate decides over the goal', () async {
      for (final goal in UserWeightGoalEntity.values) {
        await days.clear();
        await addUser.addUser(_user(goal, weeklyWeightGoalKg: rate));
        await addTrackedDay.addNewTrackedDayIfAbsent(past, 2500, 1, 1, 1);
        await addTrackedDay.updateDayCalorieGoal(past, 2600);
        expect(await goalOf(past), expected, reason: goal.name);
      }
    });
  }

  test('a day that exists keeps its goal when it is asked for again', () async {
    await addUser.addUser(_user(UserWeightGoalEntity.gainWeight));
    await addTrackedDay.addNewTrackedDayIfAbsent(past, 2500, 1, 1, 1);
    await addUser.addUser(_user(UserWeightGoalEntity.loseWeight));

    expect(
      await addTrackedDay.addNewTrackedDayIfAbsent(past, 1500, 1, 1, 1),
      isFalse,
    );
    await addTrackedDay.addDayCaloriesTracked(past, 300);
    await addTrackedDay.removeDayCaloriesTracked(past, 300);
    await addTrackedDay.increaseDayCalorieGoal(past, 100);
    await addTrackedDay.reduceDayCalorieGoal(past, 100);

    expect(await goalOf(past), UserWeightGoalEntity.gainWeight);
  });

  test('a row from an older build reads as a day without a goal', () async {
    await days.close();
    Hive.registerAdapter(_LegacyTrackedDayAdapter(), override: true);
    try {
      days = await Hive.openBox<TrackedDayDBO>('legacy');
      await days.put(
        '2026-08-20',
        TrackedDayDBO(day: past, calorieGoal: 2500, caloriesTracked: 3300),
      );
      await days.close();
    } finally {
      Hive.registerAdapter(TrackedDayDBOAdapter(), override: true);
    }
    days = await Hive.openBox<TrackedDayDBO>('legacy');
    wire();
    await addUser.addUser(_user(UserWeightGoalEntity.gainWeight));

    expect((await dataSource.getTrackedDay(past))!.caloriesTracked, 3300);
    expect(await goalOf(past), isNull);
    // Logging on it later does not re-rate it under today's goal.
    await addTrackedDay.addDayCaloriesTracked(past, 100);
    expect(await goalOf(past), isNull);
  });

  test('without a saved profile a day is stored without a goal', () async {
    await addTrackedDay.addNewTrackedDayIfAbsent(past, 2500, 1, 1, 1);
    await addTrackedDay.updateDayCalorieGoal(past, 2400);
    expect(await goalOf(past), isNull);
  });

  group('JSON export', () {
    Map<String, dynamic> exported(UserWeightGoalDBO? goal) =>
        jsonDecode(
              jsonEncode(
                TrackedDayDBO(
                  day: past,
                  calorieGoal: 2500,
                  caloriesTracked: 0,
                  weightGoal: goal,
                ).toJson(),
              ),
            )
            as Map<String, dynamic>;

    test('carries every goal, and none', () {
      for (final goal in [null, ...UserWeightGoalDBO.values]) {
        expect(TrackedDayDBO.fromJson(exported(goal)).weightGoal, goal);
      }
      expect(
        exported(UserWeightGoalDBO.gainWeight)['weightGoal'],
        'gainWeight',
      );
    });

    test('a missing or unknown goal reads as none', () {
      expect(
        TrackedDayDBO.fromJson(exported(null)..remove('weightGoal')).weightGoal,
        isNull,
      );
      for (final bad in ['recomposition', '', 2]) {
        expect(
          TrackedDayDBO.fromJson(
            exported(null)..['weightGoal'] = bad,
          ).weightGoal,
          isNull,
          reason: '$bad',
        );
      }
    });
  });

  group('importing over a day that has a goal', () {
    Future<void> trackGainDay() async {
      await addUser.addUser(_user(UserWeightGoalEntity.gainWeight));
      await addTrackedDay.addNewTrackedDayIfAbsent(past, 2500, 1, 1, 1);
      await addTrackedDay.addDayCaloriesTracked(past, 3300);
      // The goal has changed since, so the current one is the wrong answer.
      await addUser.addUser(_user(UserWeightGoalEntity.loseWeight));
    }

    test('a CSV of the same day keeps it', () async {
      await trackGainDay();
      final csv = CsvDataExporter.trackedDaysToCsv(days.values.toList());

      await dataSource.saveAllTrackedDays(
        CsvDataExporter.parseTrackedDaysFromCsv(csv),
      );

      expect((await dataSource.getTrackedDay(past))!.caloriesTracked, 3300);
      expect(await goalOf(past), UserWeightGoalEntity.gainWeight);
    });

    test('JSON from an older build keeps it', () async {
      await trackGainDay();
      final json = (await dataSource.getTrackedDay(past))!.toJson()
        ..remove('weightGoal');

      await dataSource.saveAllTrackedDays([TrackedDayDBO.fromJson(json)]);

      expect(await goalOf(past), UserWeightGoalEntity.gainWeight);
    });

    test('a goal in the file wins', () async {
      await trackGainDay();
      final json = (await dataSource.getTrackedDay(past))!.toJson()
        ..['weightGoal'] = 'maintainWeight';

      await dataSource.saveAllTrackedDays([TrackedDayDBO.fromJson(json)]);

      expect(await goalOf(past), UserWeightGoalEntity.maintainWeight);
    });

    test('a day the device does not have stays without one', () async {
      await trackGainDay();

      await dataSource.saveAllTrackedDays([
        TrackedDayDBO(day: next, calorieGoal: 2500, caloriesTracked: 3300),
      ]);

      expect(await goalOf(next), isNull);
      expect(await goalOf(past), UserWeightGoalEntity.gainWeight);
    });
  });

  test('the entity round trip keeps the goal', () {
    for (final goal in [null, ...UserWeightGoalEntity.values]) {
      final entity = TrackedDayEntity(
        day: past,
        calorieGoal: 2500,
        caloriesTracked: 0,
        weightGoal: goal,
      );
      expect(
        TrackedDayEntity.fromTrackedDayDBO(
          TrackedDayDBO.fromTrackedDayEntity(entity),
        ),
        entity,
      );
    }
  });
}
