import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_card.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/quick_add_activity_bottom_sheet.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/day_info_widget.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_table_calendar.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/test_l10n.dart';

/// The Diary's heading, calendar and entries belong to one day.
///
/// The page holds the picked day while [CalendarDayBloc], which outlives
/// it, holds the entries' day. A quick add used to rebuild the main screen,
/// so a new page opened on today over the past day's entries and total.

final _now = DateTime(2026, 10, 11, 20, 40);

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

class _FakeUpdateActivity extends Fake implements UpdateUserActivityUsecase {}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _FakeProfileBloc extends Fake implements ProfileBloc {
  @override
  void add(ProfileEvent event) {}
}

class _FakeRecipesBloc extends Fake implements RecipesBloc {
  @override
  void add(RecipesEvent event) {}
}

class _FakePreparedFoodBloc extends Fake implements PreparedFoodBloc {
  @override
  void add(PreparedFoodEvent event) {}
}

class _FakeCustomMealsBloc extends Fake implements CustomMealsBloc {
  @override
  void add(CustomMealsEvent event) {}
}

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  @override
  void add(SettingsEvent event) {}
}

class _RecordingTrendsBloc extends Fake implements TrendsBloc {
  int loads = 0;

  @override
  void add(TrendsEvent event) {
    if (event is RefreshTrendsEvent) loads++;
  }
}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async => 2000;
}

class _MacroGoals extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 200;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 60;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 90;
}

final _profile = ProfileEntity(
  id: 'p1',
  name: 'Me',
  createdAt: DateTime(2026, 1, 1),
  boxSuffix: '',
);

class _SingleProfile extends Fake implements GetProfilesUsecase {
  @override
  List<ProfileEntity> getProfiles() => [_profile];

  @override
  String get activeProfileId => 'p1';

  @override
  ProfileEntity? getActiveProfile() => _profile;
}

/// Runs [onSwitch] where the real one swaps the open boxes.
class _SwitchProfile extends Fake implements SwitchProfileUsecase {
  final Future<void> Function() onSwitch;

  _SwitchProfile(this.onSwitch);

  @override
  Future<void> switchProfile(ProfileEntity profile) => onSwitch();
}

class _OnboardedUser extends Fake implements UserRepository {
  @override
  Future<bool> hasUserData() async => true;
}

class _NoWidgetStore extends Fake implements CalorieWidgetStore {
  @override
  Future<void> clear() async {}
}

void main() {
  var boxTag = 0;

  late Box<IntakeDBO> intakeBox;
  late Box<UserActivityDBO> activityBox;
  late Box<TrackedDayDBO> trackedDayBox;
  late ConfigDataSource configDataSource;
  late _RecordingTrendsBloc trendsBloc;
  late GlobalKey<NavigatorState> navigatorKey;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() => DayBoundaryCalc.clock = () => _now);

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await locator.reset();
  });

  Future<void> setUpLocator({required int dayStartHours}) async {
    final tag = boxTag++;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('quick_add_day_${name}_$tag', bytes: Uint8List(0));
    final configBox = await open<ConfigDBO>('config');
    intakeBox = await open<IntakeDBO>('intake');
    activityBox = await open<UserActivityDBO>('activity');
    trackedDayBox = await open<TrackedDayDBO>('day');
    final db = FakeHiveDBProvider(
      configBox: configBox,
      intakeBox: intakeBox,
      trackedDayBox: trackedDayBox,
      userActivityBox: activityBox,
    );
    configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();
    await configDataSource.setConfigDayStartOffsetHours(dayStartHours);

    final configRepository = ConfigRepository(configDataSource);
    final intakeRepository = IntakeRepository(IntakeDataSource(db));
    final activityRepository = UserActivityRepository(
      UserActivityDataSource(db),
    );
    final trackedDayRepository = TrackedDayRepository(TrackedDayDataSource(db));
    final getConfig = GetConfigUsecase(configRepository);
    final getTrackedDay = GetTrackedDayUsecase(trackedDayRepository);
    final addTrackedDay = AddTrackedDayUsecase(trackedDayRepository);
    final getIntake = GetIntakeUsecase(
      intakeRepository,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    trendsBloc = _RecordingTrendsBloc();

    locator
      ..registerSingleton<DiaryBloc>(
        DiaryBloc(getTrackedDay, getConfig, getIntake),
      )
      ..registerSingleton<CalendarDayBloc>(
        CalendarDayBloc(
          GetUserActivityUsecase(activityRepository),
          getIntake,
          DeleteIntakeUsecase(intakeRepository),
          DeleteUserActivityUsecase(activityRepository, configRepository),
          getTrackedDay,
          addTrackedDay,
          UpdateIntakeUsecase(intakeRepository),
          _FakeUpdateActivity(),
          getConfig,
          AddConfigUsecase(configRepository),
        ),
      )
      ..registerSingleton<AddIntakeUsecase>(AddIntakeUsecase(intakeRepository))
      ..registerSingleton<AddTrackedDayUsecase>(addTrackedDay)
      ..registerSingleton<GetTrackedDayUsecase>(getTrackedDay)
      ..registerSingleton<GetKcalGoalUsecase>(_KcalGoal())
      ..registerSingleton<GetMacroGoalUsecase>(_MacroGoals())
      ..registerSingleton<LogUserActivityUsecase>(
        LogUserActivityUsecase(
          AddUserActivityUsecase(activityRepository),
          addTrackedDay,
          _KcalGoal(),
          _MacroGoals(),
        ),
      )
      ..registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new)
      ..registerFactory<ActivityDetailBloc>(_FakeActivityDetailBloc.new)
      ..registerSingleton<HomeBloc>(_FakeHomeBloc())
      ..registerSingleton<ProfileBloc>(_FakeProfileBloc())
      ..registerSingleton<RecipesBloc>(_FakeRecipesBloc())
      ..registerSingleton<PreparedFoodBloc>(_FakePreparedFoodBloc())
      ..registerSingleton<CustomMealsBloc>(_FakeCustomMealsBloc())
      ..registerSingleton<SettingsBloc>(_FakeSettingsBloc())
      ..registerSingleton<TrendsBloc>(trendsBloc)
      ..registerFactory<GetProfilesUsecase>(_SingleProfile.new);
  }

  // The day view shows a spinner while it loads, so pumpAndSettle would
  // never return.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The Diary as the main route, with the add screens as a bare route the
  /// quick-add sheets open over.
  Future<void> pumpApp(WidgetTester tester, {int dayStartHours = 0}) async {
    await setUpLocator(dayStartHours: dayStartHours);
    navigatorKey = GlobalKey<NavigatorState>();
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          navigatorKey: navigatorKey,
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          initialRoute: NavigationOptions.mainRoute,
          routes: {
            NavigationOptions.mainRoute: (_) =>
                const Scaffold(body: DiaryPage()),
            NavigationOptions.addMealRoute: (_) =>
                const Scaffold(body: Text('add screen')),
          },
        ),
      ),
    );
    await settle(tester);
  }

  DiaryTableCalendar calendar(WidgetTester tester) =>
      tester.widget<DiaryTableCalendar>(find.byType(DiaryTableCalendar));

  DayInfoWidget dayInfo(WidgetTester tester) =>
      tester.widget<DayInfoWidget>(find.byType(DayInfoWidget));

  Future<void> pick(WidgetTester tester, DateTime day) async {
    calendar(tester).onDateSelected(day, const {});
    await settle(tester);
  }

  Finder field(String identifier) => find.descendant(
    of: find.bySemanticsIdentifier(identifier),
    matching: find.byType(TextField),
  );

  Future<void> openSheet(WidgetTester tester, Widget sheet) async {
    navigatorKey.currentState!.pushNamed(NavigationOptions.addMealRoute);
    await settle(tester);
    showModalBottomSheet<void>(
      context: tester.element(find.text('add screen')),
      isScrollControlled: true,
      builder: (_) => sheet,
    );
    await settle(tester);
  }

  /// Opens the sheet for the day the Diary shows, as its add buttons do.
  Future<void> quickAddFood(WidgetTester tester) async {
    await openSheet(
      tester,
      QuickAddBottomSheet(
        intakeType: IntakeTypeEntity.lunch,
        day: dayInfo(tester).selectedDay,
      ),
    );
    await tester.enterText(field('quick-add-title'), 'Soup');
    await tester.enterText(field('quick-add-energy'), '300');
    await tester.pump();
    await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
    await settle(tester);
  }

  Future<void> quickAddActivity(WidgetTester tester) async {
    await openSheet(
      tester,
      QuickAddActivityBottomSheet(day: dayInfo(tester).selectedDay),
    );
    await tester.enterText(field('quick-add-activity-energy'), '150');
    await tester.pump();
    await tester.tap(find.bySemanticsIdentifier('quick-add-activity-submit'));
    await settle(tester);
  }

  /// Heading and calendar are on [day], and nothing is left over the page.
  void expectDiaryOn(WidgetTester tester, DateTime day) {
    expect(find.text('add screen'), findsNothing);
    expect(navigatorKey.currentState!.canPop(), isFalse);
    expect(calendar(tester).selectedDate, day, reason: 'calendar');
    // A UTC label of the day, as the calendar spells a tapped one (#1218).
    expect(
      DateUtils.dateOnly(dayInfo(tester).selectedDay),
      day,
      reason: 'heading',
    );
  }

  void expectSoupIn(WidgetTester tester, DateTime day) {
    expect(dayInfo(tester).lunchIntake.map((intake) => intake.meal.name), [
      'Soup',
    ], reason: 'entries');
    expect(
      DateUtils.isSameDay(dayInfo(tester).trackedDayEntity?.day, day),
      isTrue,
      reason: 'total',
    );
    expect(trackedDayBox.keys, [day.toParsedDay()]);
  }

  final today = DateTime(2026, 10, 11);
  final pastDay = DateTime(2026, 10, 9);

  testWidgets('a quick add on a past day leaves the Diary on that day', (
    tester,
  ) async {
    await pumpApp(tester);
    await pick(tester, pastDay);

    await quickAddFood(tester);

    expectDiaryOn(tester, pastDay);
    expectSoupIn(tester, pastDay);
    expect(
      find.text(l10nEn.quickAddAddedSnack(l10nEn.lunchLabel)),
      findsOneWidget,
    );
  });

  testWidgets('a quick-added activity on a past day leaves the Diary on that '
      'day', (tester) async {
    await pumpApp(tester);
    await pick(tester, pastDay);

    await quickAddActivity(tester);

    expectDiaryOn(tester, pastDay);
    expect(find.byType(ActivityCard), findsOneWidget);
    expect(
      DateUtils.isSameDay(dayInfo(tester).trackedDayEntity?.day, pastDay),
      isTrue,
    );
    expect(find.text(l10nEn.quickAddActivityAddedSnack), findsOneWidget);
  });

  testWidgets('a quick add on today leaves the Diary on today', (tester) async {
    await pumpApp(tester);

    await quickAddFood(tester);
    expectDiaryOn(tester, today);
    expectSoupIn(tester, today);

    await quickAddActivity(tester);
    expectDiaryOn(tester, today);
    expect(find.byType(ActivityCard), findsOneWidget);
  });

  group('with the day starting at 22:00', () {
    // At 20:40 on the 11th the logical day is still the 10th (#1360).
    final logicalToday = DateTime(2026, 10, 10);

    testWidgets('a quick add on today stays on the logical day', (
      tester,
    ) async {
      await pumpApp(tester, dayStartHours: 22);

      await quickAddFood(tester);

      expectDiaryOn(tester, logicalToday);
      expect(calendar(tester).currentDate, logicalToday);
      expectSoupIn(tester, logicalToday);
    });

    testWidgets('a quick add on a past day stays on that day', (tester) async {
      await pumpApp(tester, dayStartHours: 22);
      await pick(tester, pastDay);

      await quickAddFood(tester);

      expectDiaryOn(tester, pastDay);
      expect(calendar(tester).currentDate, logicalToday);
      expectSoupIn(tester, pastDay);
    });
  });

  testWidgets('a quick add reloads Trends, which the main screen keeps', (
    tester,
  ) async {
    await pumpApp(tester);

    await quickAddFood(tester);
    expect(trendsBloc.loads, 1);

    await quickAddActivity(tester);
    expect(trendsBloc.loads, 2);
  });

  group('a profile switch, which rebuilds the main screen,', () {
    Future<void> switchProfile(
      WidgetTester tester, {
      Future<void> Function()? onSwitch,
    }) async {
      ProfileSwitchCoordinator(
        _SwitchProfile(onSwitch ?? () async {}),
        _OnboardedUser(),
        calorieWidgetStore: _NoWidgetStore(),
      ).switchTo(tester.element(find.byType(DiaryPage)), _profile);
      await settle(tester);
    }

    testWidgets('opens on today with the entries of today', (tester) async {
      await pumpApp(tester);
      await pick(tester, pastDay);
      await quickAddFood(tester);

      await switchProfile(tester);

      expectDiaryOn(tester, today);
      expect(dayInfo(tester).lunchIntake, isEmpty);
      expect(dayInfo(tester).trackedDayEntity, isNull);
    });

    testWidgets("opens on the new profile's logical day", (tester) async {
      await pumpApp(tester);
      final logicalToday = DateTime(2026, 10, 10);
      await pick(tester, logicalToday);
      await quickAddFood(tester);
      await pick(tester, today);

      await switchProfile(
        tester,
        onSwitch: () => configDataSource.setConfigDayStartOffsetHours(22),
      );

      expectDiaryOn(tester, logicalToday);
      expectSoupIn(tester, logicalToday);
    });
  });
}
