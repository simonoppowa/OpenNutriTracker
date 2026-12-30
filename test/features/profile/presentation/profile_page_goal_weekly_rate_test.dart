import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/domain/entity/kcal_schedule_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_breakdown_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/profile_page.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/kcal_goal_info_screen.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../fixture/user_entity_fixtures.dart';
import '../../../helpers/fake_get_profiles.dart';
import '../../../helpers/fake_hive_db_provider.dart';
import '../../../helpers/hive_test_setup.dart';
import '../../../helpers/test_l10n.dart';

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

/// One profile, active, for the header at the top of the page.
class _OneProfile extends FakeGetProfiles {
  _OneProfile() : super(1);

  @override
  String get activeProfileId => 'profile-0';

  @override
  ProfileEntity? getActiveProfile() => getProfiles().single;
}

/// Fails the way a full disk does, before anything is stored.
class _FlakyAddUserUsecase extends AddUserUsecase {
  bool fails = false;

  _FlakyAddUserUsecase(super.userRepository);

  @override
  Future<void> addUser(UserEntity userEntity) async {
    if (fails) throw StateError('disk full');
    await super.addUser(userEntity);
  }
}

/// The page over the real bloc, use cases and calculation, with the boxes in
/// memory.
void main() {
  late Box<UserDBO> users;
  late Box<TrackedDayDBO> days;
  late UserRepository userRepo;
  late ConfigRepository configRepo;
  late TrackedDayDataSource daySource;
  late AddTrackedDayUsecase addTrackedDay;
  late _FlakyAddUserUsecase addUser;
  late GetKcalGoalUsecase homeGoal;
  late GetKcalGoalBreakdownUsecase breakdown;
  var tag = 0;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = DateTime(now.year, now.month, now.day - 1);

  setUp(() async {
    registerHiveAdaptersOnce();
    tag++;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('goal_rate_${name}_$tag', bytes: Uint8List(0));
    users = await open<UserDBO>('users');
    days = await open<TrackedDayDBO>('days');
    final configs = await open<ConfigDBO>('configs');
    await configs.put('ConfigKey', ConfigDBO.empty());
    final db = FakeHiveDBProvider(
      userBox: users,
      trackedDayBox: days,
      configBox: configs,
      userActivityBox: await open<UserActivityDBO>('activities'),
    );
    userRepo = UserRepository(UserDataSource(db));
    configRepo = ConfigRepository(ConfigDataSource(db));
    final activityRepo = UserActivityRepository(UserActivityDataSource(db));
    daySource = TrackedDayDataSource(db);
    addTrackedDay = AddTrackedDayUsecase(TrackedDayRepository(daySource));
    addUser = _FlakyAddUserUsecase(userRepo);
    homeGoal = GetKcalGoalUsecase(userRepo, configRepo, activityRepo);
    breakdown = GetKcalGoalBreakdownUsecase(userRepo, configRepo, activityRepo);

    locator.registerSingleton<HomeBloc>(_FakeHomeBloc());
    locator.registerSingleton<DiaryBloc>(_FakeDiaryBloc());
    locator.registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc());
    locator.registerSingleton<SettingsBloc>(_FakeSettingsBloc());
    locator.registerSingleton<TrendsBloc>(_FakeTrendsBloc());
    locator.registerSingleton<GetProfilesUsecase>(_OneProfile());
  });

  tearDown(() async {
    await locator.reset();
    await Hive.close();
  });

  /// Stores a profile and the rows of yesterday and today, and opens the page.
  Future<void> openPage(
    WidgetTester tester,
    UserWeightGoalEntity goal,
    double? rate, {
    BodyWeightUnit unit = BodyWeightUnit.kg,
    double? taperToKg,
  }) async {
    final base = UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
    await userRepo.updateUserData(
      UserEntity(
        birthday: base.birthday,
        heightCM: base.heightCM,
        weightKG: base.weightKG,
        gender: base.gender,
        goal: goal,
        pal: base.pal,
        weeklyWeightGoalKg: rate,
        targetWeightKg: taperToKg,
        caloriesTaperEnabled: taperToKg != null,
      ),
    );
    await configRepo.setConfigBodyWeightUnit(unit);
    for (final day in [yesterday, today]) {
      await addTrackedDay.addNewTrackedDayIfAbsent(day, 1234, 1, 1, 1);
    }

    // Made here and not in setUp, so that its events run on the test's clock.
    locator.registerSingleton<ProfileBloc>(
      ProfileBloc(
        GetUserUsecase(userRepo),
        addUser,
        addTrackedDay,
        GetConfigUsecase(configRepo),
        homeGoal,
        GetMacroGoalUsecase(configRepo),
      ),
    );

    tester.view.physicalSize = const Size(1000, 4500);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const Scaffold(body: ProfilePage())));
    await tester.pumpAndSettle();
  }

  Finder tile(String identifier) => find.byWidgetPredicate(
    (w) => w is Semantics && w.properties.identifier == identifier,
  );

  void expectTile(String identifier, String text) => expect(
    find.descendant(of: tile(identifier), matching: find.text(text)),
    findsOneWidget,
    reason: identifier,
  );

  Future<void> pickGoal(WidgetTester tester, UserWeightGoalEntity goal) async {
    await tester.tap(tile('profile-goal'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SimpleDialog),
        matching: find.text(_name(goal)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pickRate(WidgetTester tester, double? kgPerWeek) async {
    await tester.tap(tile('profile-weekly-goal'));
    await tester.pumpAndSettle();
    if (kgPerWeek != null) {
      tester.widget<Slider>(find.byType(Slider)).onChanged!(kgPerWeek);
      await tester.pumpAndSettle();
    }
    await tester.tap(
      find.text(
        kgPerWeek == null ? l10nEn.buttonResetLabel : l10nEn.dialogOKLabel,
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Home's goal is TDEE plus [adjustment], today's row has it too, and
  /// yesterday's still has the one it was tracked with.
  Future<void> expectAdjustment(double adjustment, {String? reason}) async {
    final user = await userRepo.getUserData();
    final goal = await homeGoal.getKcalGoal();
    expect(
      goal - CalorieGoalCalc.getTdee(user),
      closeTo(adjustment, 1e-6),
      reason: reason,
    );
    expect((await daySource.getTrackedDay(today))!.calorieGoal, goal);
    expect((await daySource.getTrackedDay(yesterday))!.calorieGoal, 1234);
  }

  const standard = {
    UserWeightGoalEntity.loseWeight: -500.0,
    UserWeightGoalEntity.maintainWeight: 0.0,
    UserWeightGoalEntity.gainWeight: 500.0,
  };

  // What each goal does with a stored rate: the rate that fits stays.
  const fitting = {
    UserWeightGoalEntity.loseWeight: -0.5,
    UserWeightGoalEntity.maintainWeight: 0.0,
    UserWeightGoalEntity.gainWeight: 0.5,
  };

  group('choosing a goal', () {
    for (final goal in UserWeightGoalEntity.values) {
      for (final rate in [-0.5, 0.0, 0.5, null]) {
        final fits = rate == fitting[goal];
        testWidgets('${goal.name} with a weekly rate of $rate '
            '${rate == null
                ? 'uses the standard'
                : fits
                ? 'keeps the rate'
                : 'clears the rate'}', (tester) async {
          // Coming from the goal the rate belongs to.
          await openPage(tester, switch (rate ?? 0.0) {
            < 0 => UserWeightGoalEntity.loseWeight,
            > 0 => UserWeightGoalEntity.gainWeight,
            _ => UserWeightGoalEntity.maintainWeight,
          }, rate);

          await pickGoal(tester, goal);

          final stored = await userRepo.getUserData();
          expect(stored.goal, goal);
          expect(stored.weeklyWeightGoalKg, fits ? rate : null);
          await expectAdjustment(fits ? rate! * 1100 : standard[goal]!);
          expectTile('profile-goal', _name(goal));
          expectTile(
            'profile-weekly-goal',
            !fits
                ? l10nEn.weeklyWeightGoalNoneLabel
                : switch (rate!) {
                    < 0 => '-0.50 kg/week',
                    > 0 => '+0.50 kg/week',
                    _ => l10nEn.goalMaintainWeight,
                  },
          );
        });
      }
    }

    // The slider stores kg whatever the unit, and moves in steps of 0.25 kg.
    for (final (unit, kept) in [
      (BodyWeightUnit.kg, '-0.25 kg/week'),
      (BodyWeightUnit.lb, '-0.55 lbs/week'),
      (BodyWeightUnit.st, '-0.04 st/week'),
    ]) {
      testWidgets('works the same in ${unit.name}', (tester) async {
        await openPage(
          tester,
          UserWeightGoalEntity.maintainWeight,
          null,
          unit: unit,
        );
        await pickRate(tester, -0.25);
        expectTile('profile-weekly-goal', kept);

        await pickGoal(tester, UserWeightGoalEntity.loseWeight);
        expectTile('profile-weekly-goal', kept);
        await expectAdjustment(-275);

        await pickGoal(tester, UserWeightGoalEntity.gainWeight);
        expectTile('profile-weekly-goal', l10nEn.weeklyWeightGoalNoneLabel);
        await expectAdjustment(500);
      });
    }

    testWidgets('closing the dialog changes nothing', (tester) async {
      await openPage(tester, UserWeightGoalEntity.maintainWeight, -0.5);

      await tester.tap(tile('profile-goal'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      expect(find.byType(SimpleDialog), findsNothing);
      expect((await userRepo.getUserData()).weeklyWeightGoalKg, -0.5);
      expect((await daySource.getTrackedDay(today))!.calorieGoal, 1234);
    });

    testWidgets('a failed write keeps the goal and the rate, on the page and '
        'for the next edit, and a retry works', (tester) async {
      await openPage(tester, UserWeightGoalEntity.loseWeight, -0.5);

      addUser.fails = true;
      await pickGoal(tester, UserWeightGoalEntity.gainWeight);
      expect(find.text(l10nEn.customMealsChangeFailedSnackbar), findsOneWidget);
      addUser.fails = false;

      expect((await userRepo.getUserData()).weeklyWeightGoalKg, -0.5);
      expect((await daySource.getTrackedDay(today))!.calorieGoal, 1234);
      // What the page holds is what another tile would store next.
      final held =
          (locator<ProfileBloc>().state as ProfileLoadedState).userEntity;
      expect(held.goal, UserWeightGoalEntity.loseWeight);
      expect(held.weeklyWeightGoalKg, -0.5);

      await pickGoal(tester, UserWeightGoalEntity.gainWeight);
      expect((await userRepo.getUserData()).weeklyWeightGoalKg, isNull);
      await expectAdjustment(500);
    });
  });

  group('a stored contradiction', () {
    testWidgets('is shown and calculated as before until a goal is chosen', (
      tester,
    ) async {
      await openPage(tester, UserWeightGoalEntity.maintainWeight, -0.5);

      expectTile('profile-goal', l10nEn.goalMaintainWeight);
      expectTile('profile-weekly-goal', '-0.50 kg/week');
      final stored = await userRepo.getUserData();
      expect(stored.goal, UserWeightGoalEntity.maintainWeight);
      expect(stored.weeklyWeightGoalKg, -0.5);

      // Choosing the goal that is already there is a choice as well.
      await pickGoal(tester, UserWeightGoalEntity.maintainWeight);
      expectTile('profile-weekly-goal', l10nEn.weeklyWeightGoalNoneLabel);
      await expectAdjustment(0);
    });
  });

  group('choosing a weekly rate', () {
    for (final goal in UserWeightGoalEntity.values) {
      testWidgets('decides over ${goal.name}, which a reset returns to', (
        tester,
      ) async {
        await openPage(tester, goal, null);

        for (final rate in [-0.5, 0.0, 0.5]) {
          await pickRate(tester, rate);
          expectTile('profile-goal', _name(goal));
          await expectAdjustment(rate * 1100, reason: '$rate');
        }

        await pickRate(tester, null);
        expect((await userRepo.getUserData()).goal, goal);
        await expectAdjustment(standard[goal]!);
      });
    }
  });

  testWidgets("today's row is rated by the goal that was chosen", (
    tester,
  ) async {
    await openPage(tester, UserWeightGoalEntity.loseWeight, -0.5);
    await pickGoal(tester, UserWeightGoalEntity.gainWeight);

    expect(
      (await daySource.getTrackedDay(today))!.weightGoal,
      UserWeightGoalDBO.gainWeight,
    );
    expect(
      (await daySource.getTrackedDay(yesterday))!.weightGoal,
      UserWeightGoalDBO.loseWeight,
    );
  });

  group('the explanation shows the numbers Home uses', () {
    String shown(WidgetTester tester, String key) =>
        tester.widget<Text>(find.byKey(ValueKey(key))).data!;

    Future<void> openExplanation(WidgetTester tester) async {
      await tester.pumpWidget(_app(KcalGoalInfoScreen(usecase: breakdown)));
      await tester.pumpAndSettle();
    }

    testWidgets('after the goal cleared the rate', (tester) async {
      await openPage(tester, UserWeightGoalEntity.loseWeight, -0.5);
      await pickGoal(tester, UserWeightGoalEntity.gainWeight);
      await openExplanation(tester);

      final goal = await homeGoal.getKcalGoal();
      expect(shown(tester, 'kcal-goal-summary-total'), '${goal.round()} kcal');
      expect(shown(tester, 'kcal-goal-summary-weightGoal'), '+500 kcal');
      expect(
        shown(tester, 'kcal-goal-summary-weightGoal-label'),
        l10nEn.kcalGoalInfoSummaryGoalRow(l10nEn.goalGainWeight),
      );
      // No rate is set, so none is listed.
      expect(find.text(l10nEn.weeklyWeightGoalLabel), findsNothing);
    });

    // The profile weighs 80 kg, so half of the deficit is left at 3 kg above
    // the target.
    for (final unit in BodyWeightUnit.values) {
      testWidgets('with a taper on a rate against the goal, in ${unit.name}', (
        tester,
      ) async {
        await openPage(
          tester,
          UserWeightGoalEntity.maintainWeight,
          null,
          unit: unit,
          taperToKg: 77,
        );
        await pickRate(tester, -0.5);
        await expectAdjustment(-275);
        await openExplanation(tester);

        final goal = await homeGoal.getKcalGoal();
        expect(
          shown(tester, 'kcal-goal-summary-total'),
          '${goal.round()} kcal',
        );
        expect(shown(tester, 'kcal-goal-summary-weightGoal'), '−275 kcal');
        expect(find.text(l10nEn.kcalGoalInfoTaperNote), findsOneWidget);
      });
    }
  });
}

String _name(UserWeightGoalEntity goal) => switch (goal) {
  UserWeightGoalEntity.loseWeight => l10nEn.goalLoseWeight,
  UserWeightGoalEntity.maintainWeight => l10nEn.goalMaintainWeight,
  UserWeightGoalEntity.gainWeight => l10nEn.goalGainWeight,
};

Widget _app(Widget home) => ChangeNotifierProvider(
  create: (_) => EnergyUnitProvider(),
  child: MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.supportedLocales,
    home: home,
  ),
);
