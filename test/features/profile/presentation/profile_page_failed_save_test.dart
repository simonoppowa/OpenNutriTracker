import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/domain/entity/kcal_schedule_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/calories_profile_info_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/year_of_birth_dialog.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_gender_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_goal_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_height_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_pal_category_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_target_weight_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weekly_weight_goal_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/features/profile/profile_page.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_get_profiles.dart';
import '../../../helpers/fake_hive_db_provider.dart';
import '../../../helpers/hive_test_setup.dart';
import '../../../helpers/test_l10n.dart';

/// The boxes of the active profile, which a test can swap.
class _Boxes extends FakeHiveDBProvider {
  @override
  Box<UserDBO> userBox;
  @override
  Box<TrackedDayDBO> trackedDayBox;
  @override
  Box<WeightLogDBO> weightLogBox;

  _Boxes(
    this.userBox,
    this.trackedDayBox,
    this.weightLogBox, {
    super.configBox,
    super.userActivityBox,
  });
}

/// Makes the next [failures] writes fail, and holds one back at [gate].
mixin _Flaky {
  int failures = 0;
  Completer<void>? gate;

  Future<void> check() async {
    await gate?.future;
    if (failures == 0) return;
    failures--;
    throw StateError('disk full');
  }
}

class _Users extends UserDataSource with _Flaky {
  _Users(super.db);

  @override
  Future<void> saveUserData(UserDBO userDBO) async {
    await check();
    await super.saveUserData(userDBO);
  }
}

class _Days extends TrackedDayDataSource with _Flaky {
  _Days(super.db);

  /// Like a row whose own Hive write fails: Hive then still hands out the
  /// object that was edited in place.
  @override
  Future<void> updateDayMacroGoals(
    DateTime day, {
    double? calorieGoal,
    double? carbsGoal,
    double? fatGoal,
    double? proteinGoal,
  }) async {
    if (failures > 0) {
      final row = await getTrackedDay(day);
      row?.calorieGoal = calorieGoal ?? row.calorieGoal;
      row?.carbsGoal = carbsGoal ?? row.carbsGoal;
      row?.fatGoal = fatGoal ?? row.fatGoal;
      row?.proteinGoal = proteinGoal ?? row.proteinGoal;
    }
    await check();
    await super.updateDayMacroGoals(
      day,
      calorieGoal: calorieGoal,
      carbsGoal: carbsGoal,
      fatGoal: fatGoal,
      proteinGoal: proteinGoal,
    );
  }
}

class _Weights extends WeightLogDataSource with _Flaky {
  _Weights(super.db);

  @override
  Future<void> addEntry(WeightLogDBO entry) async {
    await check();
    await super.addEntry(entry);
  }
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  int reloads = 0;

  @override
  void add(HomeEvent event) => reloads++;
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

/// One profile, for the header at the top of the page.
class _OneProfile extends FakeGetProfiles {
  _OneProfile() : super(1);

  @override
  String get activeProfileId => 'profile-0';

  @override
  ProfileEntity? getActiveProfile() => getProfiles().single;
}

/// One tile of the page: the dialogs it opens with what the user picks in
/// them, and the profile field that then holds [value].
typedef _Change = ({
  String tile,
  List<(Type, Object?)> dialogs,
  Object? Function(UserEntity user) field,
  Object? value,
});

final _changes = <String, _Change>{
  'activity': (
    tile: 'profile-activity',
    dialogs: [(SetPALCategoryDialog, UserPALEntity.veryActive)],
    field: (user) => user.pal,
    value: UserPALEntity.veryActive,
  ),
  'goal': (
    tile: 'profile-goal',
    dialogs: [(SetWeightGoalDialog, UserWeightGoalEntity.gainWeight)],
    field: (user) => user.goal,
    value: UserWeightGoalEntity.gainWeight,
  ),
  'weekly goal': (
    tile: 'profile-weekly-goal',
    dialogs: [(SetWeeklyWeightGoalDialog, const WeeklyWeightGoalSet(-0.75))],
    field: (user) => user.weeklyWeightGoalKg,
    value: -0.75,
  ),
  'cleared weekly goal': (
    tile: 'profile-weekly-goal',
    dialogs: [(SetWeeklyWeightGoalDialog, const WeeklyWeightGoalCleared())],
    field: (user) => user.weeklyWeightGoalKg,
    value: null,
  ),
  'weight': (
    tile: 'profile-weight',
    dialogs: [(SetWeightDialog, 75.0)],
    field: (user) => user.weightKG,
    value: 75.0,
  ),
  'target weight': (
    tile: 'profile-target-weight',
    dialogs: [
      (SetTargetWeightDialog, const TargetWeightDialogResult.value(65)),
    ],
    field: (user) => user.targetWeightKg,
    value: 65.0,
  ),
  'cleared target weight': (
    tile: 'profile-target-weight',
    dialogs: [
      (SetTargetWeightDialog, const TargetWeightDialogResult.cleared()),
    ],
    field: (user) => user.targetWeightKg,
    value: null,
  ),
  'calorie taper': (
    tile: 'profile-calorie-taper',
    dialogs: [],
    field: (user) => user.caloriesTaperEnabled,
    value: true,
  ),
  'height': (
    tile: 'profile-height',
    dialogs: [(SetHeightDialog, 170.0)],
    field: (user) => user.heightCM,
    value: 170.0,
  ),
  'age': (
    tile: 'profile-age',
    dialogs: [(YearOfBirthDialog, 1992)],
    field: (user) => user.birthday,
    value: DateTime(1992, 7, 1),
  ),
  'gender': (
    tile: 'profile-gender',
    dialogs: [(SetGenderDialog, UserGenderEntity.male)],
    field: (user) => (user.gender, user.caloriesProfile),
    value: (UserGenderEntity.male, null),
  ),
  'gender with a calorie profile': (
    tile: 'profile-gender',
    dialogs: [
      (SetGenderDialog, UserGenderEntity.nonBinary),
      (CaloriesProfileInfoDialog, CaloriesProfileEntity.estrogenTypical),
    ],
    field: (user) => (user.gender, user.caloriesProfile),
    value: (UserGenderEntity.nonBinary, CaloriesProfileEntity.estrogenTypical),
  ),
  'gender with the calorie profile dialog closed': (
    tile: 'profile-gender',
    dialogs: [
      (SetGenderDialog, UserGenderEntity.nonBinary),
      (CaloriesProfileInfoDialog, null),
    ],
    field: (user) => (user.gender, user.caloriesProfile),
    value: (UserGenderEntity.nonBinary, CaloriesProfileEntity.averaged),
  ),
  'calorie profile': (
    tile: 'profile-calories-profile',
    dialogs: [
      (CaloriesProfileInfoDialog, CaloriesProfileEntity.estrogenTypical),
    ],
    field: (user) => user.caloriesProfile,
    value: CaloriesProfileEntity.estrogenTypical,
  ),
};

List<Object?> _fields(UserEntity user) => [
  user.birthday,
  user.heightCM,
  user.weightKG,
  user.gender,
  user.caloriesProfile,
  user.goal,
  user.pal,
  user.weeklyWeightGoalKg,
  user.targetWeightKg,
  user.caloriesTaperEnabled,
];

UserEntity _someone({double weightKG = 80}) => UserEntity(
  birthday: DateTime(1990, 12, 31),
  heightCM: 180,
  weightKG: weightKG,
  gender: UserGenderEntity.nonBinary,
  goal: UserWeightGoalEntity.loseWeight,
  pal: UserPALEntity.sedentary,
  weeklyWeightGoalKg: -0.5,
  targetWeightKg: 78,
);

/// A change on the You tab that cannot be saved, over the real bloc, use
/// cases and calculation, with the boxes in memory.
void main() {
  late _Boxes boxes;
  late _Users users;
  late _Days days;
  late _Weights weights;
  late _FakeHomeBloc home;
  late UserRepository userRepo;
  late WeightLogRepository weightRepo;
  late AddTrackedDayUsecase addTrackedDay;
  late GetKcalGoalUsecase kcalGoal;
  late ConfigRepository configRepo;
  var tag = 0;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  Future<Box<T>> open<T>(String name) =>
      Hive.openBox<T>('failed_save_${name}_${tag++}', bytes: Uint8List(0));

  setUp(() async {
    registerHiveAdaptersOnce();
    final configs = await open<ConfigDBO>('configs');
    await configs.put('ConfigKey', ConfigDBO.empty());
    boxes = _Boxes(
      await open('users'),
      await open('days'),
      await open('weights'),
      configBox: configs,
      userActivityBox: await open<UserActivityDBO>('activities'),
    );
    users = _Users(boxes);
    days = _Days(boxes);
    weights = _Weights(boxes);
    home = _FakeHomeBloc();
    userRepo = UserRepository(users);
    weightRepo = WeightLogRepository(weights);
    configRepo = ConfigRepository(ConfigDataSource(boxes));
    addTrackedDay = AddTrackedDayUsecase(TrackedDayRepository(days));
    kcalGoal = GetKcalGoalUsecase(
      userRepo,
      configRepo,
      UserActivityRepository(UserActivityDataSource(boxes)),
    );
    locator
      ..registerSingleton<HomeBloc>(home)
      ..registerSingleton<DiaryBloc>(_FakeDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<SettingsBloc>(_FakeSettingsBloc())
      ..registerSingleton<TrendsBloc>(_FakeTrendsBloc())
      ..registerSingleton<GetProfilesUsecase>(_OneProfile())
      ..registerSingleton<GetUserUsecase>(GetUserUsecase(userRepo))
      ..registerSingleton<AddWeightLogUsecase>(
        AddWeightLogUsecase(weightRepo, userRepo),
      );
  });

  tearDown(() async {
    await locator.reset();
    await Hive.close();
  });

  /// Everything a change can write, as stored for the active profile.
  Map<String, Object?> stored() => {
    'user': _fields(UserEntity.fromUserDBO(users.userDataOrNull!)),
    'goals': [for (final day in boxes.trackedDayBox.values) day.calorieGoal],
    'weights': {
      for (final MapEntry(:key, :value) in boxes.weightLogBox.toMap().entries)
        key: (value.weightKg, value.note),
    },
  };

  Future<void> storeProfile(UserEntity user) async {
    await userRepo.updateUserData(user);
    await addTrackedDay.addNewTrackedDayIfAbsent(
      today,
      await kcalGoal.getKcalGoal(),
      1,
      1,
      1,
    );
  }

  Future<void> openPage(WidgetTester tester) async {
    await storeProfile(_someone());
    // Made here and not in setUp, so that its events run on the test's clock.
    locator.registerSingleton<ProfileBloc>(
      ProfileBloc(
        locator(),
        AddUserUsecase(userRepo),
        addTrackedDay,
        GetConfigUsecase(configRepo),
        kcalGoal,
        GetMacroGoalUsecase(configRepo),
      ),
    );
    tester.view.physicalSize = const Size(1000, 4500);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: const Scaffold(body: ProfilePage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> make(WidgetTester tester, _Change change) async {
    await tester.tap(find.bySemanticsIdentifier(change.tile));
    await tester.pumpAndSettle();
    for (final (dialog, picked) in change.dialogs) {
      Navigator.of(tester.element(find.byType(dialog))).pop(picked);
      await tester.pumpAndSettle();
    }
  }

  List<String?> tileTexts(WidgetTester tester, String tile) => [
    for (final text in tester.widgetList<Text>(
      find.descendant(
        of: find.bySemanticsIdentifier(tile),
        matching: find.byType(Text),
      ),
    ))
      text.data,
  ];

  UserEntity held() =>
      (locator<ProfileBloc>().state as ProfileLoadedState).userEntity;

  final message = find.text(l10nEn.customMealsChangeFailedSnackbar);

  for (final MapEntry(key: name, value: change) in _changes.entries) {
    final writes = {
      'the profile': () => users.failures = 1,
      "today's goal": () => days.failures = 1,
      "today's goal, nor the old one again,": () => days.failures = 1000,
      'anything': () =>
          users.failures = days.failures = weights.failures = 1000,
      if (name == 'weight') 'the weight log': () => weights.failures = 1,
    };
    for (final MapEntry(key: what, value: fail) in writes.entries) {
      testWidgets('$name: when $what cannot be saved, nothing changes, one '
          'message says so, and a retry works', (tester) async {
        await openPage(tester);
        final before = stored();
        final shownBefore = tileTexts(tester, change.tile);
        final valueBefore = change.field(held());
        expect(valueBefore, isNot(change.value));

        fail();
        await make(tester, change);

        expect(message, findsOneWidget);
        expect(stored(), before);
        expect(tileTexts(tester, change.tile), shownBefore);
        expect(change.field(held()), valueBefore);

        users.failures = days.failures = weights.failures = 0;
        await make(tester, change);

        expect(message, findsNothing);
        final user = await userRepo.getUserData();
        expect(change.field(user), change.value);
        expect(change.field(held()), change.value);
        expect(
          boxes.trackedDayBox.values.single.calorieGoal,
          await kcalGoal.getKcalGoal(),
        );
      });
    }

    testWidgets('$name: a change that is saved reloads Home once and shows no '
        'message', (tester) async {
      await openPage(tester);
      await make(tester, change);

      expect(find.byType(SnackBar), findsNothing);
      expect(change.field(await userRepo.getUserData()), change.value);
      expect(home.reloads, 1);
    });
  }

  for (final (what, fail) in [
    ('the profile', () => users.failures = 1),
    ("today's goal", () => days.failures = 1),
  ]) {
    testWidgets("today's earlier weight and note come back when $what cannot "
        'be saved', (tester) async {
      await openPage(tester);
      await weightRepo.addEntry(
        WeightLogEntity(date: today, weightKg: 80, note: 'after a run'),
      );
      final before = stored();

      fail();
      await make(tester, _changes['weight']!);

      expect(message, findsOneWidget);
      expect(stored(), before);
    });
  }

  test('a weight that cannot be put back does not hide the first error', () {
    return expectLater(
      locator<AddWeightLogUsecase>().putBackOnFailure(today, () async {
        await boxes.weightLogBox.close();
        throw StateError('the first error');
      }),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('first'),
        ),
      ),
    );
  });

  testWidgets('when the old values cannot be put back either, the page shows '
      'what is stored', (tester) async {
    await openPage(tester);

    days.failures = 1;
    users.gate = Completer();
    await make(tester, _changes['height']!);
    // The new height goes through, the old one does not any more.
    final first = users.gate!;
    users.gate = Completer();
    first.complete();
    await tester.pump();
    users.failures = 1;
    users.gate!.complete();
    await tester.pumpAndSettle();

    expect(message, findsOneWidget);
    expect((await userRepo.getUserData()).heightCM, 170);
    expect(held().heightCM, 170);
    expect(tileTexts(tester, 'profile-height').join(), contains('170'));
  });

  group('two quick changes', () {
    for (final firstFails in [false, true]) {
      testWidgets(
        firstFails
            ? 'keep the second when the first cannot be saved'
            : 'are both saved',
        (tester) async {
          await openPage(tester);

          final gate = users.gate = Completer();
          if (firstFails) users.failures = 1;
          await make(tester, _changes['height']!);
          await make(tester, _changes['activity']!);
          expect((await userRepo.getUserData()).heightCM, 180);
          users.gate = null;
          gate.complete();
          await tester.pumpAndSettle();

          final user = await userRepo.getUserData();
          expect(user.heightCM, firstFails ? 180 : 170);
          expect(user.pal, UserPALEntity.veryActive);
          expect(held().heightCM, user.heightCM);
          expect(held().pal, user.pal);
          expect(message, firstFails ? findsOneWidget : findsNothing);
          expect(
            boxes.trackedDayBox.values.single.calorieGoal,
            await kcalGoal.getKcalGoal(),
          );
        },
      );
    }

    testWidgets('that both fail show one message', (tester) async {
      await openPage(tester);
      users.failures = 1000;
      final gate = users.gate = Completer();
      await make(tester, _changes['height']!);
      await make(tester, _changes['activity']!);
      users.gate = null;
      gate.complete();
      await tester.pumpAndSettle();
      expect(message, findsOneWidget);

      // And no second one is waiting behind it.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  testWidgets('leaving the page during the save still shows the message', (
    tester,
  ) async {
    await openPage(tester);
    final before = stored();
    final gate = users.gate = Completer();
    users.failures = 1;
    await make(tester, _changes['height']!);

    unawaited(
      Navigator.of(tester.element(find.byType(ProfilePage))).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('elsewhere')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsNothing);
    users.gate = null;
    gate.complete();
    await tester.pumpAndSettle();

    expect(message, findsOneWidget);
    expect(stored(), before);
  });

  group('a profile switch', () {
    late Box<UserDBO> otherUsers;
    late Box<TrackedDayDBO> otherDays;
    late Box<WeightLogDBO> otherWeights;

    /// Swaps in the boxes of a second profile, and returns those of the first.
    void swap() {
      final (u, d, w) = (
        boxes.userBox,
        boxes.trackedDayBox,
        boxes.weightLogBox,
      );
      boxes
        ..userBox = otherUsers
        ..trackedDayBox = otherDays
        ..weightLogBox = otherWeights;
      (otherUsers, otherDays, otherWeights) = (u, d, w);
    }

    Future<Map<String, Object?>> storeOther() async {
      otherUsers = await open('users');
      otherDays = await open('days');
      otherWeights = await open('weights');
      swap();
      await storeProfile(_someone(weightKG: 60));
      final other = stored();
      swap();
      return other;
    }

    for (final name in ['height', 'weight', 'calorie taper']) {
      testWidgets('that overtakes a $name change drops it', (tester) async {
        await openPage(tester);
        final other = await storeOther();
        final before = stored();

        final gate = Completer<void>();
        final switching = withProfileSwitchLock(() async {
          await gate.future;
          swap();
        });
        await make(tester, _changes[name]!);
        gate.complete();
        await switching;
        await tester.pumpAndSettle();

        expect(find.byType(SnackBar), findsNothing);
        expect(stored(), other);
        swap();
        expect(stored(), before);
      });

      testWidgets('during a $name change that fails waits, and leaves both '
          'profiles as they were', (tester) async {
        await openPage(tester);
        final other = await storeOther();
        final before = stored();

        final gate = users.gate = Completer();
        users.failures = 1;
        await make(tester, _changes[name]!);
        var switched = false;
        final switching = withProfileSwitchLock(() async {
          swap();
          switched = true;
        });
        await tester.pump();
        expect(switched, isFalse);
        users.gate = null;
        gate.complete();
        await switching;
        await tester.pumpAndSettle();

        expect(message, findsOneWidget);
        expect(stored(), other);
        swap();
        expect(stored(), before);
      });
    }
  });
}
