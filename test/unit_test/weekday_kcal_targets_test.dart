import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_gender_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_pal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/kcal_schedule_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_breakdown_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/set_day_boundary_usecase.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';

import '../fixture/physical_activity_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

class _FakeProductsRepository extends Fake implements ProductsRepository {}

class _FakeSearchCache extends Fake implements RemoteSearchCacheDataSource {}

class _FakeSetDayBoundary extends Fake implements SetDayBoundaryUsecase {}

class _FakeContext extends Fake implements BuildContext {}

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

class _FakeTrendsBloc extends Fake implements TrendsBloc {
  @override
  TrendsState get state => const TrendsInitial();

  @override
  void add(TrendsEvent event) {}
}

/// Fails to write the goal of [failsOn], as a full disk would.
class _FlakyAddTrackedDay extends AddTrackedDayUsecase {
  DateTime? failsOn;

  _FlakyAddTrackedDay(super.trackedDayRepository);

  @override
  Future<void> updateDayCalorieGoal(DateTime day, double calorieGoal) async {
    if (day.toParsedDay() == failsOn?.toParsedDay()) {
      throw StateError('disk full');
    }
    await super.updateDayCalorieGoal(day, calorieGoal);
  }
}

final _toast = MealEntity(
  code: null,
  name: 'Toast',
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: 100,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: 200,
    carbohydrates100: 40,
    fat100: 2,
    proteins100: 6,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

/// Calorie targets of chosen weekdays (#749), over real boxes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 2026-10-05 is a Monday.
  final monday = DateTime.utc(2026, 10, 5);
  DateTime dayAfterMonday(int days) => monday.add(Duration(days: days));

  late Box<ConfigDBO> appConfigBox;
  late Box<ConfigDBO> configBox;
  late Box<ConfigDBO> otherConfigBox;
  late Box<UserDBO> userBox;
  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> trackedDayBox;
  late Box<UserActivityDBO> activityBox;
  late FakeHiveDBProvider db;
  late ConfigDataSource config;
  late GetKcalGoalUsecase kcalGoal;
  late GetMacroGoalUsecase macroGoal;
  late GetKcalGoalBreakdownUsecase breakdown;
  late LogUserActivityUsecase logActivity;
  late MealDetailBloc mealDetailBloc;
  late SettingsBloc settingsBloc;
  late _FlakyAddTrackedDay addTrackedDay;
  late ProfileBloc profileBloc;

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    DayBoundaryCalc.clock = () => DateTime(2026, 10, 7, 12);
    addTearDown(() => DayBoundaryCalc.clock = DateTime.now);

    final tag = DateTime.now().microsecondsSinceEpoch;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('weekday_targets_${name}_$tag');
    appConfigBox = await open<ConfigDBO>('app_config');
    configBox = await open<ConfigDBO>('config');
    otherConfigBox = await open<ConfigDBO>('other_config');
    userBox = await open<UserDBO>('user');
    intakeBox = await open<IntakeDBO>('intake');
    trackedDayBox = await open<TrackedDayDBO>('day');
    activityBox = await open<UserActivityDBO>('activity');
    db = FakeHiveDBProvider(
      appConfigBox: appConfigBox,
      configBox: configBox,
      userBox: userBox,
      intakeBox: intakeBox,
      trackedDayBox: trackedDayBox,
      userActivityBox: activityBox,
    );
    config = ConfigDataSource(db);
    await config.initializeConfig();
    await UserDataSource(db).saveUserData(
      UserDBO(
        birthday: DateTime(1990, 6, 15),
        heightCM: 175,
        weightKG: 72,
        gender: UserGenderDBO.female,
        goal: UserWeightGoalDBO.loseWeight,
        pal: UserPALDBO.active,
      ),
    );

    final configRepository = ConfigRepository(config);
    final users = UserRepository(UserDataSource(db));
    final activities = UserActivityRepository(UserActivityDataSource(db));
    final trackedDays = TrackedDayRepository(TrackedDayDataSource(db));
    addTrackedDay = _FlakyAddTrackedDay(trackedDays);
    kcalGoal = GetKcalGoalUsecase(users, configRepository, activities);
    macroGoal = GetMacroGoalUsecase(configRepository);
    breakdown = GetKcalGoalBreakdownUsecase(
      users,
      configRepository,
      activities,
    );
    logActivity = LogUserActivityUsecase(
      AddUserActivityUsecase(activities),
      addTrackedDay,
      kcalGoal,
      macroGoal,
    );
    mealDetailBloc = MealDetailBloc(
      AddIntakeUsecase(IntakeRepository(IntakeDataSource(db))),
      addTrackedDay,
      kcalGoal,
      macroGoal,
      GetTrackedDayUsecase(trackedDays),
      _FakeProductsRepository(),
      _FakeSearchCache(),
    );
    settingsBloc = SettingsBloc(
      GetConfigUsecase(configRepository),
      AddConfigUsecase(configRepository),
      addTrackedDay,
      kcalGoal,
      macroGoal,
      _FakeSearchCache(),
      GetTrackedDayUsecase(trackedDays),
      _FakeSetDayBoundary(),
    );
    profileBloc = ProfileBloc(
      GetUserUsecase(users),
      AddUserUsecase(users),
      addTrackedDay,
      GetConfigUsecase(configRepository),
      kcalGoal,
      macroGoal,
    );
    locator.registerSingleton<SettingsBloc>(settingsBloc);
    locator.registerSingleton<HomeBloc>(_FakeHomeBloc());
    locator.registerSingleton<DiaryBloc>(_FakeDiaryBloc());
    locator.registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc());
    locator.registerSingleton<TrendsBloc>(_FakeTrendsBloc());
  });

  tearDown(() async {
    await mealDetailBloc.close();
    await settingsBloc.close();
    await profileBloc.close();
    await locator.reset();
    for (final box in <Box<dynamic>>[
      appConfigBox,
      configBox,
      otherConfigBox,
      userBox,
      intakeBox,
      trackedDayBox,
      activityBox,
    ]) {
      await box.deleteFromDisk();
    }
  });

  Future<double> normalGoal() => kcalGoal.getKcalGoal(applySchedule: false);

  Future<void> logWalk(DateTime day) => logActivity.logActivity(
    UserActivityEntity(
      'walk-${day.toParsedDay()}',
      30,
      150,
      day,
      PhysicalActivityFixtures.moderateBicycling,
    ),
    day: day,
  );

  Future<void> logToast(DateTime day) => mealDetailBloc.addIntake(
    _FakeContext(),
    'g',
    '100',
    IntakeTypeEntity.breakfast,
    _toast,
    day,
  );

  TrackedDayDBO? row(DateTime day) => trackedDayBox.get(day.toParsedDay());

  Future<void> putRow(DateTime day, double goal) => trackedDayBox.put(
    day.toParsedDay(),
    TrackedDayDBO(day: day, calorieGoal: goal, caloriesTracked: 300),
  );

  group('the goal of a day', () {
    test('is the same on every weekday without a schedule', () async {
      final goals = {
        for (var i = 0; i < 7; i++)
          await kcalGoal.getKcalGoal(day: dayAfterMonday(i)),
        await kcalGoal.getKcalGoal(),
        await normalGoal(),
      };
      expect(goals, hasLength(1));
    });

    test('is the target itself on its weekday, untouched by the weight goal '
        'and the manual adjustment, and the normal goal on the rest', () async {
      final before = await normalGoal();
      await config.setConfigWeekdayKcalTargets({1: 2600, 6: 1800});
      expect(await kcalGoal.getKcalGoal(day: monday), 2600);
      expect(await kcalGoal.getKcalGoal(day: dayAfterMonday(5)), 1800);
      expect(await kcalGoal.getKcalGoal(day: dayAfterMonday(1)), before);

      await config.setConfigKcalAdjustment(-400);
      final user = userBox.values.single
        ..weightKG = 60
        ..goal = UserWeightGoalDBO.gainWeight;
      await user.save();
      expect(await kcalGoal.getKcalGoal(day: monday), 2600);
      expect(await kcalGoal.getKcalGoal(day: dayAfterMonday(1)), isNot(before));
    });

    test('adds the activities of that day, not those of today', () async {
      await config.setConfigWeekdayKcalTargets({1: 2600});
      await logWalk(DateTime.utc(2026, 10, 7));
      expect(await kcalGoal.getKcalGoal(day: monday), 2600);

      await logWalk(monday);
      expect(await kcalGoal.getKcalGoal(day: monday), 2750);
      expect(await kcalGoal.getKcalGoal(), await normalGoal());
    });

    test('is never below the recommended minimum of the user', () async {
      await config.setConfigWeekdayKcalTargets({1: 600});
      expect(await kcalGoal.getKcalGoal(day: monday), 1200);

      final user = userBox.values.single..gender = UserGenderDBO.male;
      await user.save();
      expect(await kcalGoal.getKcalGoal(day: monday), 1500);

      expect(
        CalorieGoalCalc.effectiveScheduledKcalTarget(
          600,
          gender: UserGenderEntity.nonBinary,
          caloriesProfile: CaloriesProfileEntity.testosteroneTypical,
        ),
        1500,
      );
    });

    test('is the normal goal where the stored target is damaged', () async {
      await config.setConfigWeekdayKcalTargets({
        -1: 2000,
        0: 2000,
        1: 0,
        2: -2000,
        3: 499,
        4: 10001,
        5: 2100,
        8: 2000,
      });
      final normal = await normalGoal();
      for (var i = 0; i < 7; i++) {
        expect(
          await kcalGoal.getKcalGoal(day: dayAfterMonday(i)),
          i == 4 ? 2100 : normal,
          reason: 'weekday ${i + 1}',
        );
      }
    });

    test('changes at the day boundary, not at midnight', () async {
      await config.setConfigDayStartOffset(4, 30);
      await config.setConfigWeekdayKcalTargets({1: 2600, 2: 2200});

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 6, 4, 29);
      expect(await kcalGoal.getKcalGoal(), 2600);
      expect((await breakdown.getBreakdown()).totalKcalGoal, 2600);
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 6, 4, 30);
      expect(await kcalGoal.getKcalGoal(), 2200);

      // A moment is resolved, a Diary cell already names its day.
      expect(await kcalGoal.getKcalGoal(day: DateTime(2026, 10, 6, 2)), 2600);
      for (final cell in [DateTime.utc(2026, 10, 6), DateTime(2026, 10, 6)]) {
        expect(await kcalGoal.getKcalGoal(day: cell), 2200);
      }
    });

    test('is that of the row it is written to, at every hour of a year, '
        'clock changes included', () async {
      const boundary = 4 * 60 + 30;
      final targets = {for (var day = 1; day <= 7; day++) day: 2000 + day};
      await config.setConfigDayStartOffset(4, 30);
      await config.setConfigWeekdayKcalTargets(targets);

      for (var hour = 0; hour < 366 * 24; hour += 5) {
        final moment = DateTime.fromMillisecondsSinceEpoch(
          DateTime.utc(2026).millisecondsSinceEpoch + hour * 3600 * 1000 + 1,
        );
        final rowDay = DateTime.parse(
          '${DayBoundaryCalc.dayKeyOf(moment, boundary)}T12:00:00Z',
        );
        expect(
          await kcalGoal.getKcalGoal(day: moment),
          targets[rowDay.weekday],
          reason: '$moment',
        );
      }
    });

    test('is explained by the breakdown and split into macros', () async {
      await config.setConfigWeekdayKcalTargets({3: 2400});
      await logWalk(DateTime.utc(2026, 10, 7));

      final result = await breakdown.getBreakdown();
      final goal = await kcalGoal.getKcalGoal();
      expect(goal, 2550);
      expect(result.totalKcalGoal, goal);
      expect(result.scheduledKcalTarget, 2400);
      expect(result.scheduledWeekday, DateTime.wednesday);
      expect(result.carbsGoalGrams, await macroGoal.getCarbsGoal(goal));
    });
  });

  group('logging', () {
    test('ahead of time files the goal of that day', () async {
      final normal = await normalGoal();
      await config.setConfigWeekdayKcalTargets({1: 2600});

      await logToast(dayAfterMonday(7));
      await logToast(dayAfterMonday(8));
      await logWalk(dayAfterMonday(14));

      expect(row(dayAfterMonday(7))!.calorieGoal, 2600);
      expect(
        row(dayAfterMonday(7))!.proteinGoal,
        await macroGoal.getProteinsGoal(2600),
      );
      expect(row(dayAfterMonday(8))!.calorieGoal, normal);
      expect(row(dayAfterMonday(14))!.calorieGoal, 2750);
    });

    test('shows the goal of a day that has no row yet', () async {
      await config.setConfigWeekdayKcalTargets({1: 2600});
      final loaded = mealDetailBloc.stream.first;
      mealDetailBloc.add(LoadDailyTotalsEvent(dayAfterMonday(7)));
      expect((await loaded).dayKcalGoal, 2600);
    });
  });

  group('changing the schedule', () {
    // Today is Wednesday, 2026-10-07.
    test('rewrites today and days logged ahead, and no past day', () async {
      final wednesdays = {
        'last': DateTime.utc(2026, 9, 30),
        'today': DateTime.utc(2026, 10, 7),
        // A row keyed from a local label.
        'next': DateTime(2026, 10, 14),
      };
      for (final day in wednesdays.values) {
        await putRow(day, 1999);
      }
      await putRow(DateTime.utc(2026, 10, 8), 1888);
      await logWalk(wednesdays['next']!);

      await settingsBloc.setKcalSchedule(
        const KcalScheduleEntity(weekdayTargets: {3: 2400}),
      );

      expect(row(wednesdays['last']!)!.calorieGoal, 1999);
      expect(row(wednesdays['today']!)!.calorieGoal, 2400);
      expect(row(wednesdays['next']!)!.calorieGoal, 2550);
      expect(row(wednesdays['next']!)!.caloriesTracked, 300);
      expect(
        row(DateTime.utc(2026, 10, 8))!.calorieGoal,
        1888,
        reason: 'Thursday has no target before or after',
      );
      expect(trackedDayBox, hasLength(4), reason: 'no row is created');
    });

    test('back to none restores the normal goal from today on', () async {
      final normal = await normalGoal();
      await settingsBloc.setKcalSchedule(
        const KcalScheduleEntity(weekdayTargets: {3: 2400}),
      );
      await putRow(DateTime.utc(2026, 9, 30), 2400);
      await putRow(DateTime.utc(2026, 10, 7), 2400);
      await putRow(DateTime.utc(2026, 10, 14), 2400);

      await settingsBloc.setKcalSchedule(KcalScheduleEntity.none);

      expect((await settingsBloc.getKcalSchedule()).weekdayTargets, isEmpty);
      expect(row(DateTime.utc(2026, 9, 30))!.calorieGoal, 2400);
      expect(row(DateTime.utc(2026, 10, 7))!.calorieGoal, normal);
      expect(row(DateTime.utc(2026, 10, 14))!.calorieGoal, normal);
    });

    test('counts from the logical today', () async {
      // 02:00 on Thursday with a 04:00 boundary is still Wednesday.
      await config.setConfigDayStartOffset(4, 0);
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 8, 2);
      await putRow(DateTime.utc(2026, 10, 7), 1999);

      await settingsBloc.setKcalSchedule(
        const KcalScheduleEntity(weekdayTargets: {3: 2400}),
      );

      expect(row(DateTime.utc(2026, 10, 7))!.calorieGoal, 2400);
    });
  });

  group('pausing the schedule', () {
    // Today is Wednesday, 2026-10-07.
    const active = KcalScheduleEntity(weekdayTargets: {3: 2400, 4: 1800});
    const paused = KcalScheduleEntity(
      weekdayTargets: {3: 2400, 4: 1800},
      paused: true,
    );
    final lastWednesday = DateTime.utc(2026, 9, 30);
    final today = DateTime.utc(2026, 10, 7);
    final tomorrow = DateTime.utc(2026, 10, 8);
    final friday = DateTime.utc(2026, 10, 9);
    // A row keyed from a local label.
    final nextWednesday = DateTime(2026, 10, 14);

    test('in the middle of a day gives today and days logged ahead the '
        'normal goal, resuming gives the target back, and past days '
        'keep theirs', () async {
      final normal = await normalGoal();
      await settingsBloc.setKcalSchedule(active);
      await putRow(lastWednesday, 2400);
      await logToast(today);
      await logWalk(today);
      await logToast(tomorrow);
      await logToast(nextWednesday);
      await putRow(friday, 1888);
      expect(row(today)!.calorieGoal, 2550);

      await settingsBloc.setKcalSchedule(paused);

      expect(await settingsBloc.getKcalSchedule(), paused);
      expect(row(lastWednesday)!.calorieGoal, 2400);
      expect(row(today)!.calorieGoal, normal + 150);
      expect(
        row(today)!.proteinGoal,
        await macroGoal.getProteinsGoal(normal + 150),
      );
      expect(row(today)!.caloriesTracked, 200);
      expect(row(tomorrow)!.calorieGoal, normal);
      expect(row(nextWednesday)!.calorieGoal, normal);
      expect(await kcalGoal.getKcalGoal(), normal + 150);

      await putRow(DateTime.utc(2026, 10, 6), 1777);
      await settingsBloc.setKcalSchedule(active);

      expect(row(lastWednesday)!.calorieGoal, 2400);
      expect(row(DateTime.utc(2026, 10, 6))!.calorieGoal, 1777);
      expect(row(today)!.calorieGoal, 2550);
      expect(row(tomorrow)!.calorieGoal, 1800);
      expect(row(nextWednesday)!.calorieGoal, 2400);
      expect(
        row(friday)!.calorieGoal,
        1888,
        reason: 'Friday has no target before or after',
      );
    });

    test('creates no row for a day without entries, and one logged while '
        'paused gets the normal goal', () async {
      final normal = await normalGoal();
      await settingsBloc.setKcalSchedule(active);
      await settingsBloc.setKcalSchedule(paused);
      expect(trackedDayBox, isEmpty);

      await logToast(today);
      await logToast(tomorrow);
      expect(row(today)!.calorieGoal, normal);
      expect(row(tomorrow)!.calorieGoal, normal);
    });

    test('counts from the logical today', () async {
      // 02:00 on Thursday with a 04:00 boundary is still Wednesday.
      final normal = await normalGoal();
      await config.setConfigDayStartOffset(4, 0);
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 8, 2);
      await settingsBloc.setKcalSchedule(active);
      await putRow(DateTime.utc(2026, 10, 6), 1777);
      await putRow(today, 2400);

      await settingsBloc.setKcalSchedule(paused);

      expect(row(DateTime.utc(2026, 10, 6))!.calorieGoal, 1777);
      expect(row(today)!.calorieGoal, normal);
      expect(await kcalGoal.getKcalGoal(), normal);
    });

    test(
      'brings back a fixed goal, or the goal of the chosen equation',
      () async {
        await settingsBloc.setKcalSchedule(paused);
        final iom = await kcalGoal.getKcalGoal();
        await config.setConfigEnergyEquation('mifflinStJeor');
        final mifflin = await kcalGoal.getKcalGoal();
        expect(mifflin, isNot(iom));
        expect(mifflin, await normalGoal());

        await config.setConfigFixedKcalGoal(1750);
        expect(await kcalGoal.getKcalGoal(), 1750);
        await settingsBloc.setKcalSchedule(active);
        expect(await kcalGoal.getKcalGoal(), 2400);
      },
    );

    test('leaves gram macro goals as they are', () async {
      await config.setConfigMacroGoalGrams(200, 120, 60);
      await settingsBloc.setKcalSchedule(active);
      await logToast(today);
      await settingsBloc.setKcalSchedule(paused);

      expect(row(today)!.calorieGoal, await normalGoal());
      expect(row(today)!.carbsGoal, 200);
      expect(row(today)!.proteinGoal, 120);
      expect(row(today)!.fatGoal, 60);
    });

    test('is what the breakdown explains', () async {
      await settingsBloc.setKcalSchedule(paused);
      final result = await breakdown.getBreakdown();
      expect(result.scheduledKcalTarget, isNull);
      expect(result.scheduledWeekday, isNull);
      expect(result.totalKcalGoal, await normalGoal());
    });

    test('that fails leaves the targets in effect, and a retry reaches '
        'every row', () async {
      final normal = await normalGoal();
      await settingsBloc.setKcalSchedule(active);
      await putRow(today, 2400);
      await putRow(nextWednesday, 2400);

      addTrackedDay.failsOn = nextWednesday;
      await expectLater(settingsBloc.setKcalSchedule(paused), throwsStateError);
      expect(await settingsBloc.getKcalSchedule(), active);
      expect(row(today)!.calorieGoal, 2400);

      addTrackedDay.failsOn = null;
      await settingsBloc.setKcalSchedule(paused);
      expect(row(today)!.calorieGoal, normal);
      expect(row(nextWednesday)!.calorieGoal, normal);
    });
  });

  group('an exception for a single date', () {
    // Today is Wednesday, 2026-10-07.
    final today = DateTime.utc(2026, 10, 7);
    final thursday = DateTime.utc(2026, 10, 8);
    final nextWednesday = DateTime.utc(2026, 10, 14);
    const weekdays = KcalScheduleEntity(weekdayTargets: {3: 2400});

    KcalScheduleEntity withDates(
      Map<String, int?> dates, {
      bool paused = false,
    }) => KcalScheduleEntity(
      weekdayTargets: weekdays.weekdayTargets,
      dateTargets: dates,
      paused: paused,
    );

    test('goes before the target of its weekday, on that date only', () async {
      final normal = await normalGoal();
      await settingsBloc.setKcalSchedule(
        withDates({'2026-10-14': 2800, '2026-10-08': 1900, '2026-10-21': null}),
      );
      await logWalk(nextWednesday);

      expect(await kcalGoal.getKcalGoal(day: today), 2400);
      expect(await kcalGoal.getKcalGoal(day: thursday), 1900);
      expect(await kcalGoal.getKcalGoal(day: nextWednesday), 2950);
      expect(
        await kcalGoal.getKcalGoal(day: DateTime.utc(2026, 10, 21)),
        normal,
      );
      expect(await kcalGoal.getKcalGoal(day: DateTime.utc(2026, 10, 28)), 2400);
    });

    test('replaces a fixed goal, or brings it back', () async {
      await config.setConfigFixedKcalGoal(1750);
      await settingsBloc.setKcalSchedule(
        withDates({'2026-10-07': null, '2026-10-08': 1900}),
      );
      expect(await kcalGoal.getKcalGoal(), 1750);
      expect(await kcalGoal.getKcalGoal(day: thursday), 1900);
    });

    test('is never below the recommended minimum of the user', () async {
      await settingsBloc.setKcalSchedule(withDates({'2026-10-08': 600}));
      expect(await kcalGoal.getKcalGoal(day: thursday), 1200);
      final user = await profileBloc.getUser();
      user.gender = UserGenderEntity.male;
      await putRow(thursday, 1200);
      await profileBloc.updateUser(user);
      expect(row(thursday)!.calorieGoal, 1500);
    });

    test('that is damaged is ignored, so the weekday applies', () async {
      await config.setConfigWeekdayKcalTargets(
        {3: 2400},
        dateTargets: {
          '2026-10-07': 499,
          '2026-10-14': 10001,
          '2026-10-7': 2000,
          '2026-02-30': 2000,
          'holiday': null,
          '2026-10-08': 1900,
        },
      );
      expect((await settingsBloc.getKcalSchedule()).dateTargets, {
        '2026-10-08': 1900,
      });
      expect(await kcalGoal.getKcalGoal(day: today), 2400);
      expect(await kcalGoal.getKcalGoal(day: nextWednesday), 2400);
    });

    test('starts and ends at the day boundary, not at midnight', () async {
      await config.setConfigDayStartOffset(4, 30);
      await settingsBloc.setKcalSchedule(withDates({'2026-10-07': 2800}));
      final normal = await normalGoal();

      DayBoundaryCalc.clock = () => DateTime(2026, 10, 7, 4, 29);
      expect(await kcalGoal.getKcalGoal(), normal);
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 7, 4, 30);
      expect(await kcalGoal.getKcalGoal(), 2800);
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 8, 4, 29);
      expect(await kcalGoal.getKcalGoal(), 2800);
      expect((await breakdown.getBreakdown()).totalKcalGoal, 2800);
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 8, 4, 30);
      expect(await kcalGoal.getKcalGoal(), normal);
    });

    test('added or removed rewrites its day from today on, and no past or '
        'other day', () async {
      final normal = await normalGoal();
      final lastThursday = DateTime.utc(2026, 10, 1);
      final friday = DateTime.utc(2026, 10, 9);
      await settingsBloc.setKcalSchedule(weekdays);
      await putRow(lastThursday, 1777);
      await putRow(friday, 1888);
      await logToast(today);
      await logToast(thursday);
      await logToast(nextWednesday);

      await settingsBloc.setKcalSchedule(
        withDates({
          '2026-10-01': 2100,
          '2026-10-07': null,
          '2026-10-08': 1900,
          '2026-10-14': 2800,
          '2026-10-15': 2000,
        }),
      );
      expect(row(lastThursday)!.calorieGoal, 1777);
      expect(row(today)!.calorieGoal, normal);
      expect(row(thursday)!.calorieGoal, 1900);
      expect(row(thursday)!.proteinGoal, await macroGoal.getProteinsGoal(1900));
      expect(row(nextWednesday)!.calorieGoal, 2800);
      expect(row(friday)!.calorieGoal, 1888);
      expect(trackedDayBox, hasLength(5), reason: 'no row is created');

      await settingsBloc.setKcalSchedule(weekdays);
      expect(row(today)!.calorieGoal, 2400);
      expect(row(thursday)!.calorieGoal, normal);
      expect(row(nextWednesday)!.calorieGoal, 2400);
      expect(row(friday)!.calorieGoal, 1888);
    });

    test('is paused with the rest and comes back with it', () async {
      final normal = await normalGoal();
      const dates = {'2026-10-08': 1900};
      await settingsBloc.setKcalSchedule(withDates(dates));
      await logToast(thursday);
      expect(row(thursday)!.calorieGoal, 1900);

      await settingsBloc.setKcalSchedule(withDates(dates, paused: true));
      expect(row(thursday)!.calorieGoal, normal);
      await settingsBloc.setKcalSchedule(withDates(dates));
      expect(row(thursday)!.calorieGoal, 1900);
    });

    test('works without any weekday target', () async {
      final normal = await normalGoal();
      await logToast(thursday);
      await settingsBloc.setKcalSchedule(
        const KcalScheduleEntity(dateTargets: {'2026-10-08': 1900}),
      );
      expect(row(thursday)!.calorieGoal, 1900);
      await settingsBloc.setKcalSchedule(KcalScheduleEntity.none);
      expect(row(thursday)!.calorieGoal, normal);
    });

    test('is told apart from a weekday target by the breakdown', () async {
      await settingsBloc.setKcalSchedule(withDates({'2026-10-07': 2800}));
      final forDate = await breakdown.getBreakdown();
      expect(forDate.scheduledKcalTarget, 2800);
      expect(forDate.scheduledWeekday, isNull);
      expect(forDate.summary().total, 2800);

      await settingsBloc.setKcalSchedule(withDates({'2026-10-07': null}));
      final normal = await breakdown.getBreakdown();
      expect(normal.scheduledKcalTarget, isNull);
      expect(normal.totalKcalGoal, await normalGoal());
    });
  });

  group('a day that lists entries but has no row', () {
    final today = DateTime.utc(2026, 10, 7);
    final sunday = dayAfterMonday(6);
    final nextMonday = dayAfterMonday(7);

    /// Logs on [day], which has no row after that, as a boundary move can
    /// leave it.
    Future<void> logWithoutRow(DateTime day) async {
      await logToast(day);
      await trackedDayBox.delete(day.toParsedDay());
    }

    Future<void> rebuild() => ensureTrackedDaysMatchEntries(db, config);

    test('ahead of time gets the normal goal during a pause, not the target '
        'of an earlier day', () async {
      final normal = await normalGoal();
      await config.setConfigWeekdayKcalTargets({1: 2600}, paused: true);
      await putRow(monday, 2600);
      await putRow(sunday, normal);
      await logWithoutRow(nextMonday);

      await rebuild();

      expect(row(nextMonday)!.calorieGoal, normal);
      expect(row(nextMonday)!.caloriesTracked, 200);
      expect(
        row(nextMonday)!.carbsGoal,
        closeTo(await macroGoal.getCarbsGoal(normal), 1e-6),
      );
      expect(row(nextMonday)!.weightGoal, UserWeightGoalDBO.loseWeight);
      expect(row(monday)!.calorieGoal, 2600, reason: 'a past day');
    });

    test('ahead of time gets its own target while it is in effect, plus its '
        'activities', () async {
      await config.setConfigWeekdayKcalTargets(
        {1: 2600},
        dateTargets: {'2026-10-12': 3000, '2026-10-19': 600},
      );
      // From before the target was raised to 2600.
      await putRow(monday, 2400);
      await putRow(sunday, 2000);
      await logWalk(nextMonday);
      await trackedDayBox.delete(nextMonday.toParsedDay());
      await logWithoutRow(dayAfterMonday(14));
      await logWithoutRow(dayAfterMonday(21));

      await rebuild();

      expect(row(nextMonday)!.calorieGoal, 3150);
      expect(row(dayAfterMonday(14))!.calorieGoal, 1200, reason: 'the minimum');
      expect(row(dayAfterMonday(21))!.calorieGoal, 2600);
    });

    test('keeps gram macro goals as set', () async {
      await config.setConfigMacroGoalGrams(210, 130, 70);
      await config.setConfigWeekdayKcalTargets({1: 2600}, paused: true);
      await putRow(monday, 2600);
      await logWalk(nextMonday);
      await trackedDayBox.delete(nextMonday.toParsedDay());

      await rebuild();

      final rebuilt = row(nextMonday)!;
      expect(rebuilt.calorieGoal, await normalGoal() + 150);
      expect(rebuilt.macroGoalsInGrams, isTrue);
      expect(
        [rebuilt.carbsGoal, rebuilt.proteinGoal, rebuilt.fatGoal],
        [210, 130, 70],
      );
    });

    test('gets a goal beside a day without one', () async {
      await config.setConfigWeekdayKcalTargets({1: 2600}, paused: true);
      await putRow(sunday, 0);
      await logWithoutRow(nextMonday);

      await rebuild();

      expect(row(nextMonday)!.calorieGoal, await normalGoal());
    });

    for (final paused in [true, false]) {
      test('in the past starts from a day with the same target, '
          '${paused ? 'paused' : 'in effect'}', () async {
        await config.setConfigWeekdayKcalTargets({1: 2800}, paused: paused);
        await putRow(dayAfterMonday(-7), 2600);
        await putRow(dayAfterMonday(-1), 1900);
        await logWithoutRow(monday);

        await rebuild();

        expect(row(monday)!.calorieGoal, 2600);
        expect(row(dayAfterMonday(-7))!.calorieGoal, 2600);
        expect(row(dayAfterMonday(-1))!.calorieGoal, 1900);
      });
    }

    test('is today by the boundary that is set, also after a move', () async {
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 7, 2);
      final normal = await normalGoal();
      // Tuesday and Monday, the days a move to 04:00 reaches.
      await config.setConfigWeekdayKcalTargets({
        1: 2600,
        2: 2700,
      }, paused: true);
      await putRow(dayAfterMonday(-7), 2600);
      await putRow(dayAfterMonday(-6), 2700);
      await logToast(DateTime(2026, 10, 6, 2));
      await logToast(DateTime(2026, 10, 7, 2));
      await logToast(DateTime(2026, 10, 13, 2));
      // Only the days after the entries have rows: the 6th goes, to be made.
      await trackedDayBox.delete('2026-10-06');

      await moveDayBoundary(db, config, 4, 0);

      expect(row(nextMonday)!.calorieGoal, normal, reason: 'ahead');
      expect(row(dayAfterMonday(1))!.calorieGoal, normal, reason: 'today');
      expect(row(monday)!.calorieGoal, 2600, reason: 'yesterday');
    });

    test('follows the nearest day without a schedule, or a user to work out '
        'the goal for', () async {
      await putRow(today, 1950);
      await logWithoutRow(nextMonday);
      await rebuild();
      expect(row(nextMonday)!.calorieGoal, 1950);

      await config.setConfigWeekdayKcalTargets({1: 2600}, paused: true);
      await trackedDayBox.delete(nextMonday.toParsedDay());
      await userBox.clear();
      await rebuild();
      expect(row(nextMonday)!.calorieGoal, 1950);
    });
  });

  test('a failed change leaves the previous schedule and rows, and a retry '
      'brings every row in line', () async {
    final normal = await normalGoal();
    final today = DateTime.utc(2026, 10, 7);
    final nextWednesday = DateTime.utc(2026, 10, 14);
    await settingsBloc.setKcalSchedule(
      const KcalScheduleEntity(weekdayTargets: {3: 2400}),
    );
    await putRow(today, 2400);
    await putRow(nextWednesday, 2400);

    addTrackedDay.failsOn = nextWednesday;
    await expectLater(
      settingsBloc.setKcalSchedule(KcalScheduleEntity.none),
      throwsStateError,
    );
    expect((await settingsBloc.getKcalSchedule()).weekdayTargets, {3: 2400});
    expect(row(today)!.calorieGoal, 2400);

    addTrackedDay.failsOn = null;
    await settingsBloc.setKcalSchedule(KcalScheduleEntity.none);
    expect(row(today)!.calorieGoal, normal);
    expect(row(nextWednesday)!.calorieGoal, normal);
  });

  test('a profile change that raises the minimum also raises the target of '
      'a day logged ahead, and of no past day', () async {
    await settingsBloc.setKcalSchedule(
      const KcalScheduleEntity(weekdayTargets: {5: 1200}),
    );
    await putRow(DateTime.utc(2026, 10, 2), 1200);
    await putRow(DateTime.utc(2026, 10, 9), 1200);

    final user = await profileBloc.getUser();
    user.gender = UserGenderEntity.male;
    await profileBloc.updateUser(user);

    expect(row(DateTime.utc(2026, 10, 2))!.calorieGoal, 1200);
    expect(row(DateTime.utc(2026, 10, 9))!.calorieGoal, 1500);
  });

  group('storage', () {
    test('keeps the targets with the profile', () async {
      await config.setConfigWeekdayKcalTargets(
        {1: 2600},
        dateTargets: {'2026-10-08': null},
        paused: true,
      );
      final other = ConfigDataSource(
        FakeHiveDBProvider(
          appConfigBox: appConfigBox,
          configBox: otherConfigBox,
        ),
      );
      expect((await other.getConfig()).weekdayKcalTargets, isNull);
      expect((await other.getConfig()).weekdayKcalTargetsPaused, isNull);
      expect((await other.getConfig()).dateKcalTargets, isNull);
      await other.initializeConfig();
      await other.setConfigWeekdayKcalTargets({2: 2000});
      expect((await config.getConfig()).weekdayKcalTargets, {1: 2600});
      expect((await config.getConfig()).weekdayKcalTargetsPaused, isTrue);
    });

    test(
      'survives closing the box, and other settings do not drop it',
      () async {
        await config.setConfigWeekdayKcalTargets(
          {1: 2600, 7: 1900},
          dateTargets: {'2026-10-08': 1900, '2026-10-09': null},
          paused: true,
        );
        await config.setConfigKcalAdjustment(100);
        await configBox.close();
        configBox = await Hive.openBox<ConfigDBO>(configBox.name);

        final reopened = ConfigDataSource(
          FakeHiveDBProvider(appConfigBox: appConfigBox, configBox: configBox),
        );
        expect((await reopened.getConfig()).weekdayKcalTargets, {
          1: 2600,
          7: 1900,
        });
        expect((await reopened.getConfig()).weekdayKcalTargetsPaused, isTrue);
        expect((await reopened.getConfig()).dateKcalTargets, {
          '2026-10-08': 1900,
          '2026-10-09': null,
        });
      },
    );
  });
}
