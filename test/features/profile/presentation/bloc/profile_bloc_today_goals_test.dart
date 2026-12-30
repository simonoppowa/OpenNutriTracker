import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/kcal_schedule_entity.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';

import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

typedef _Goals = (double kcal, double? carbs, double? fat, double? protein);

/// What every row starts with, so a goal that was not rewritten shows.
const _Goals _old = (2500, 1, 2, 3);

UserEntity _user() => UserEntity(
  birthday: DateTime(1990, 6, 15),
  heightCM: 180,
  weightKG: 80,
  gender: UserGenderEntity.male,
  goal: UserWeightGoalEntity.maintainWeight,
  pal: UserPALEntity.sedentary,
);

void main() {
  var boxTag = 0;
  late _SwitchableDb db;
  late _FailableTrackedDays trackedDays;
  late GetKcalGoalUsecase kcalGoal;
  late ProfileBloc bloc;
  late List<String> reloads;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = DateTime(now.year, now.month, now.day - 1);
  final tomorrow = DateTime(now.year, now.month, now.day + 1);

  /// The boxes of one profile, with a 50/20/30 macro split.
  Future<FakeHiveDBProvider> openProfile() async {
    final tag = boxTag++;
    Future<Box<T>> box<T>(String name) =>
        Hive.openBox<T>('today_goals_${name}_$tag', bytes: Uint8List(0));
    final profile = FakeHiveDBProvider(
      configBox: await box<ConfigDBO>('config'),
      userActivityBox: await box<UserActivityDBO>('activity'),
      userBox: await box<UserDBO>('user'),
      trackedDayBox: await box<TrackedDayDBO>('day'),
    );
    await profile.configBox.put(
      'ConfigKey',
      ConfigDBO.empty()
        ..userCarbGoalPct = 0.5
        ..userFatGoalPct = 0.2
        ..userProteinGoalPct = 0.3,
    );
    await UserRepository(UserDataSource(profile)).updateUserData(_user());
    return profile;
  }

  Future<void> addRow(DateTime day, [FakeHiveDBProvider? profile]) =>
      (profile ?? db.active).trackedDayBox.put(
        day.toParsedDay(),
        TrackedDayDBO(
          day: day,
          calorieGoal: _old.$1,
          caloriesTracked: 700,
          carbsGoal: _old.$2,
          fatGoal: _old.$3,
          proteinGoal: _old.$4,
        ),
      );

  _Goals goalsOf(DateTime day, [FakeHiveDBProvider? profile]) {
    final row = (profile ?? db.active).trackedDayBox.get(day.toParsedDay())!;
    return (row.calorieGoal, row.carbsGoal, row.fatGoal, row.proteinGoal);
  }

  _Goals splitOf(double kcal) =>
      (kcal, kcal * 0.5 / 4, kcal * 0.2 / 9, kcal * 0.3 / 4);

  void expectGoals(_Goals actual, _Goals expected) {
    expect(actual.$1, closeTo(expected.$1, 1e-9), reason: 'calories');
    expect(actual.$2, closeTo(expected.$2!, 1e-9), reason: 'carbs');
    expect(actual.$3, closeTo(expected.$3!, 1e-9), reason: 'fat');
    expect(actual.$4, closeTo(expected.$4!, 1e-9), reason: 'protein');
  }

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    db = _SwitchableDb(await openProfile());
    final configs = ConfigRepository(ConfigDataSource(db));
    final users = UserRepository(UserDataSource(db));
    trackedDays = _FailableTrackedDays(db);
    kcalGoal = GetKcalGoalUsecase(
      users,
      configs,
      UserActivityRepository(UserActivityDataSource(db)),
    );
    reloads = [];
    locator
      ..registerSingleton<HomeBloc>(_FakeHomeBloc(reloads))
      ..registerSingleton<DiaryBloc>(_FakeDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<SettingsBloc>(_FakeSettingsBloc())
      ..registerSingleton<TrendsBloc>(_FakeTrendsBloc());
    bloc = ProfileBloc(
      GetUserUsecase(users),
      AddUserUsecase(users),
      AddTrackedDayUsecase(TrackedDayRepository(trackedDays)),
      GetConfigUsecase(configs),
      kcalGoal,
      GetMacroGoalUsecase(configs),
    );
  });

  tearDown(() async {
    await bloc.close();
    await locator.reset();
    await Hive.close();
  });

  group('all four goals of today follow a change of', () {
    final changes = <String, void Function(UserEntity)>{
      'the weight': (user) => user.weightKG = 95,
      'the height': (user) => user.heightCM = 165,
      'the birthday': (user) => user.birthday = DateTime(1960, 1, 1),
      'the gender': (user) => user.gender = UserGenderEntity.female,
      'the activity level': (user) => user.pal = UserPALEntity.veryActive,
      'the goal': (user) => user.goal = UserWeightGoalEntity.loseWeight,
      'the weekly goal': (user) => user.weeklyWeightGoalKg = -0.25,
    };
    for (final MapEntry(key: name, value: change) in changes.entries) {
      test(name, () async {
        await addRow(today);
        final before = await kcalGoal.getKcalGoal();
        final user = _user();
        change(user);

        await bloc.updateUser(user);

        final live = await kcalGoal.getKcalGoal();
        expect(live, isNot(closeTo(before, 1)));
        expectGoals(goalsOf(today), splitOf(live));
      });
    }

    test('the calorie taper', () async {
      final user = _user()
        ..goal = UserWeightGoalEntity.loseWeight
        ..weeklyWeightGoalKg = -0.5
        ..targetWeightKg = 79;
      await UserRepository(UserDataSource(db)).updateUserData(user);
      await addRow(today);
      final before = await kcalGoal.getKcalGoal();

      await bloc.setCaloriesTaperEnabled(true);

      final live = await kcalGoal.getKcalGoal();
      expect(live, isNot(closeTo(before, 1)));
      expectGoals(goalsOf(today), splitOf(live));
    });
  });

  test('the energy burned today is part of all four goals', () async {
    await addRow(today);
    final base = await kcalGoal.getKcalGoal();
    await UserActivityRepository(UserActivityDataSource(db)).addUserActivity(
      UserActivityEntity(
        'run',
        30,
        300,
        DateTime.now(),
        PhysicalActivityEntity.custom,
        userKcal: 300,
      ),
    );

    await bloc.updateUser(_user());

    expectGoals(goalsOf(today), splitOf(base + 300));
  });

  test('past days, days ahead and what was eaten stay as they are', () async {
    for (final day in [yesterday, today, tomorrow]) {
      await addRow(day);
    }

    await bloc.updateUser(_user()..weightKG = 95);

    expect(goalsOf(yesterday), _old);
    expect(goalsOf(tomorrow), _old);
    expect(goalsOf(today), isNot(_old));
    expect(
      db.trackedDayBox.values.map((row) => row.caloriesTracked),
      everyElement(700),
    );
  });

  test('without a row for today none is created', () async {
    await addRow(yesterday);

    await bloc.updateUser(_user()..weightKG = 95);

    expect(db.trackedDayBox.keys, [yesterday.toParsedDay()]);
    expect(goalsOf(yesterday), _old);
    expect(db.userBox.values.single.weightKG, 95);
    expect(reloads, ['home']);
  });

  test('the four goals are stored in one write', () async {
    await addRow(today);
    final writes = <Object?>[];
    final sub = db.trackedDayBox.watch().listen((e) => writes.add(e.key));
    addTearDown(sub.cancel);

    await bloc.updateUser(_user()..weightKG = 95);
    await pumpEventQueue();

    expect(writes, [today.toParsedDay()]);
  });

  test('a write that fails changes none of the goals, and saving again '
      'changes all', () async {
    await addRow(today);
    trackedDays.failMacroGoals = true;

    await expectLater(
      bloc.updateUser(_user()..weightKG = 95),
      throwsA(isA<StateError>()),
    );
    expect(goalsOf(today), _old);

    trackedDays.failMacroGoals = false;
    await bloc.updateUser(_user()..weightKG = 95);
    expectGoals(goalsOf(today), splitOf(await kcalGoal.getKcalGoal()));
  });

  group('when the profile is switched meanwhile', () {
    test('a save queued behind the switch touches neither profile', () async {
      final first = db.active;
      final second = await openProfile();
      await addRow(today, first);
      await addRow(today, second);
      final release = Completer<void>();
      final held = withTrackedDayLock(() => release.future);
      final switched = withProfileSwitchLock(() async => db.active = second);

      final saved = bloc.updateUser(_user()..weightKG = 95);
      release.complete();
      await Future.wait([held, switched, saved]);

      for (final profile in [first, second]) {
        expect(goalsOf(today, profile), _old);
        expect(profile.userBox.values.single.weightKG, 80);
      }
      expect(reloads, isEmpty);
    });

    test('a save that already runs finishes in its own profile', () async {
      final first = db.active;
      final second = await openProfile();
      await addRow(today, first);
      await addRow(today, second);
      late double live;

      final saved = bloc.updateUser(_user()..weightKG = 95);
      final switched = withProfileSwitchLock(() async {
        live = await kcalGoal.getKcalGoal();
        db.active = second;
      });
      await Future.wait([saved, switched]);

      expectGoals(goalsOf(today, first), splitOf(live));
      expect(goalsOf(today, second), _old);
      expect(second.userBox.values.single.weightKG, 80);
    });
  });
}

/// Resolves its boxes from the [active] profile on every access, as the real
/// provider does.
class _SwitchableDb extends FakeHiveDBProvider {
  FakeHiveDBProvider active;

  _SwitchableDb(this.active);

  @override
  Box<ConfigDBO> get configBox => active.configBox;
  @override
  Box<ConfigDBO> get appConfigBox => active.appConfigBox;
  @override
  Box<UserActivityDBO> get userActivityBox => active.userActivityBox;
  @override
  Box<UserDBO> get userBox => active.userBox;
  @override
  Box<TrackedDayDBO> get trackedDayBox => active.trackedDayBox;
}

/// Fails to store the macro goals while [failMacroGoals].
class _FailableTrackedDays extends TrackedDayDataSource {
  bool failMacroGoals = false;

  _FailableTrackedDays(super.db);

  @override
  Future<void> updateDayMacroGoals(
    DateTime day, {
    double? calorieGoal,
    double? carbsGoal,
    double? fatGoal,
    double? proteinGoal,
  }) async {
    if (failMacroGoals) throw StateError('disk full');
    await super.updateDayMacroGoals(
      day,
      calorieGoal: calorieGoal,
      carbsGoal: carbsGoal,
      fatGoal: fatGoal,
      proteinGoal: proteinGoal,
    );
  }
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  final List<String> _reloads;

  _FakeHomeBloc(this._reloads);

  @override
  void add(HomeEvent event) => _reloads.add('home');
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
