import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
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
import 'package:opennutritracker/core/data/dbo/fasting_session_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_custom_activity_template_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intakes_usecase.dart';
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
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/day_info_widget.dart';
import 'package:opennutritracker/features/fasting/data/data_source/fasting_data_source.dart';
import 'package:opennutritracker/features/fasting/data/repository/fasting_repository.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/acknowledge_fasting_warning_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/cancel_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/complete_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/get_active_fasting_session_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/start_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/quick_snack/domain/usecase/undo_intake_usecase.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/physical_activity_entity_fixtures.dart';
import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/test_l10n.dart';

/// Between the box swap and the reload that follows it, Home, the Diary and
/// the fasting timer still show the previous profile. What the user does
/// there belongs to that profile, so it must not reach the one that is
/// active by then.
///
/// Both profiles hold an entry of the same id, as they do after the same
/// backup was imported into both: "the entry is not there" is no protection.
void main() {
  setUpAll(registerHiveAdaptersOnce);

  late _App app;

  tearDown(() async {
    await app.close();
    await locator.reset();
  });

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = DateUtils.addDaysToDate(today, -1);

  /// Each write, and a check that it did its work when nothing got in the
  /// way.
  final writes = <String, (Future<void> Function(), void Function())>{
    'Home: delete a meal entry': (
      () => app.home.deleteIntakeItem(app.shownIntake),
      () {
        expect(app.first.intakeBox.values.map((i) => i.id), ['egg']);
        expect(app.rowOf(app.first).caloriesTracked, 400);
      },
    ),
    'Home: edit a meal entry': (
      () => app.home.updateIntakeItem('toast', {'amount': 50.0}),
      () => expect(app.rowOf(app.first).caloriesTracked, 450),
    ),
    'Home: delete an activity': (
      () => app.home.deleteUserActivityItem(app.shownActivity),
      () {
        expect(app.first.userActivityBox.values.map((a) => a.id), ['run']);
        expect(app.rowOf(app.first).calorieGoal, 2000);
      },
    ),
    'Home: edit an activity': (
      () => app.home.updateUserActivityItem(app.shownActivity, 60),
      () => expect(app.rowOf(app.first).calorieGoal, 2640),
    ),
    'Home: log water': (
      () => app.home.addWaterIntake(250),
      () => expect(app.first.waterIntakeBox.length, 2),
    ),
    'Home: undo the last water': (
      () => app.home.undoLastWaterIntake(),
      () => expect(app.first.waterIntakeBox.isEmpty, isTrue),
    ),
    'Diary: delete a meal entry': (
      () => app.diaryDay.deleteIntakeItem(_NoContext(), app.shownIntake, today),
      () {
        expect(app.first.intakeBox.values.map((i) => i.id), ['egg']);
        expect(app.rowOf(app.first).caloriesTracked, 400);
      },
    ),
    'Diary: edit a meal entry': (
      () => app.diaryDay.updateIntakeItem('toast', {'amount': 50.0}, today),
      () => expect(app.rowOf(app.first).caloriesTracked, 450),
    ),
    'Diary: delete an activity': (
      () => app.diaryDay.deleteUserActivityItem(
        _NoContext(),
        app.shownActivity,
        today,
      ),
      () {
        expect(app.first.userActivityBox.values.map((a) => a.id), ['run']);
        expect(app.rowOf(app.first).calorieGoal, 2000);
      },
    ),
    'Diary: edit an activity': (
      () => app.diaryDay.updateUserActivityItem(app.shownActivity, 60, today),
      () => expect(app.rowOf(app.first).calorieGoal, 2640),
    ),
    'Fasting: start a fast': (
      () async => app.fasting.add(const FastingStartRequested(60)),
      () => expect(app.first.fastingBox.length, 2),
    ),
    'Fasting: end the fast': (
      () async => app.fasting.add(const FastingCancelRequested()),
      () => expect(app.first.fastingBox.values.single.cancelledAt, isNotNull),
    ),
    'Fasting: the fast reaches its target': (
      () async => app.fasting.add(
        FastingTicked(DateTime.now().add(const Duration(days: 2))),
      ),
      () => expect(app.first.fastingBox.values.single.completedAt, isNotNull),
    ),
  };

  for (final MapEntry(key: name, value: (write, expectDone))
      in writes.entries) {
    group(name, () {
      setUp(() async {
        app = await _App.open(today, yesterday);
        await app.load();
      });

      test('works without a switch', () async {
        final other = app.contentsOf(app.second);
        await write();
        await pumpEventQueue(times: 200);

        expectDone();
        expect(app.contentsOf(app.second), other);
      });

      test('after the switch and before the reload it changes neither '
          'profile', () async {
        final shown = app.contentsOf(app.first);
        final other = app.contentsOf(app.second);
        await app.switchToSecond();

        await write();
        await pumpEventQueue(times: 200);

        expect(app.contentsOf(app.second), other);
        expect(app.contentsOf(app.first), shown);
      });

      test('during the switch it changes neither profile', () async {
        final shown = app.contentsOf(app.first);
        final other = app.contentsOf(app.second);
        final release = Completer<void>();
        final switched = withProfileSwitchLock(() async {
          app.db.active = app.second;
          await release.future;
        });
        await pumpEventQueue();

        final written = write();
        await pumpEventQueue();
        release.complete();
        await switched;
        await written;
        await pumpEventQueue(times: 200);

        expect(app.contentsOf(app.second), other);
        expect(app.contentsOf(app.first), shown);
      });

      test('started before a switch that is waiting, it never changes the '
          'new profile', () async {
        final other = app.contentsOf(app.second);
        final release = Completer<void>();
        unawaited(withTrackedDayLock(() => release.future));
        final switched = app.switchToSecond();

        final written = write();
        await pumpEventQueue();
        release.complete();
        await switched;
        await written;
        await pumpEventQueue(times: 200);

        expect(app.contentsOf(app.second), other);
      });

      test('after the reload it works on the new profile', () async {
        final outgoing = app.contentsOf(app.first);
        await app.switchToSecond();
        await app.load();
        final before = app.contentsOf(app.second);

        await write();
        await pumpEventQueue(times: 200);

        expect(app.contentsOf(app.second), isNot(before));
        expect(app.contentsOf(app.first), outgoing);
      });
    });
  }

  test('a Home load that began before the switch and ended after it does not '
      'open the new profile to writes', () async {
    app = await _App.open(today, yesterday);
    await app.load();
    final other = app.contentsOf(app.second);
    // Its first read is under way; the rest reads the other boxes.
    final loaded = app.home.stream.firstWhere((s) => s is HomeLoadedState);
    app.home.add(const LoadItemsEvent());
    final switched = app.switchToSecond();
    await loaded;
    await switched;

    await app.home.deleteIntakeItem(app.shownIntake);

    expect(app.contentsOf(app.second), other);
  });

  test('after a switch that failed and a reload, Home and the Diary change '
      'the profile that stayed', () async {
    app = await _App.open(today, yesterday);
    await app.load();
    await expectLater(
      withProfileSwitchLock<void>(() async => throw StateError('damaged')),
      throwsStateError,
    );
    // Why ManageProfilesScreen has to reload the tabs as well.
    expect(app.home.showsActiveProfile, isFalse);
    expect(app.diaryDay.showsActiveProfile, isFalse);
    await app.load();

    await app.home.deleteIntakeItem(app.shownIntake);

    expect(app.first.intakeBox.values.map((i) => i.id), ['egg']);
  });

  test('undo of a food logged before the switch leaves the new profile '
      'alone', () async {
    app = await _App.open(today, yesterday);
    final loggedOn = ProfileStamp.now();
    final other = app.contentsOf(app.second);
    await app.switchToSecond();

    final undone = await app.undo.undoIntake(
      'toast',
      today,
      loggedOn: loggedOn,
    );

    expect(undone, isFalse);
    expect(app.contentsOf(app.second), other);
  });

  testWidgets('dropping an entry on another meal moves it, and after a switch '
      'does nothing', (tester) async {
    app = await _App.open(today, yesterday);
    await app.loadIn(tester);
    await tester.pumpWidget(
      _page(
        SingleChildScrollView(
          child: IntakeVerticalList(
            day: today,
            title: 'Lunch',
            listIcon: Icons.lunch_dining_outlined,
            addMealType: AddMealType.lunchType,
            intakeList: const [],
            usesImperialUnits: false,
            onDeleteIntakeCallback: (_, _) {},
          ),
        ),
      ),
    );
    void drop() =>
        tester
            .widget<DragTarget<IntakeEntity>>(
              find.byType(DragTarget<IntakeEntity>),
            )
            .onAcceptWithDetails!(
          DragTargetDetails(data: app.shownIntake, offset: Offset.zero),
        );
    final before = app.contentsOf(app.first);
    final other = app.contentsOf(app.second);

    await app.switchToSecond();
    drop();
    await _settle(tester);

    expect(app.contentsOf(app.second), other);
    expect(app.contentsOf(app.first), before);

    app.db.active = app.first;
    await app.loadIn(tester);
    drop();
    await _settle(tester);

    expect(app.mealsOf(app.first, today), {'Toast': IntakeTypeEntity.lunch});
    expect(app.rowOf(app.first).caloriesTracked, 500);
  });

  /// What the Diary copies from the day before to today, by what is tapped.
  final copies = <String, Future<void> Function(WidgetTester)>{
    'a meal section': (tester) async {
      await tester.tap(find.bySemanticsIdentifier('intake-section-menu').first);
      await _settle(tester);
      await tester.tap(find.text(l10nEn.dialogCopyLabel));
      await _settle(tester);
      await tester.tap(find.text(l10nEn.dialogOKLabel));
    },
    'a meal entry': (tester) async {
      await tester.longPress(find.text('Egg'));
      await _settle(tester);
      await tester.tap(find.text(l10nEn.dialogCopyLabel.toUpperCase()));
      await _settle(tester);
      await tester.tap(find.text(l10nEn.dialogOKLabel));
    },
    'the activity section': (tester) async {
      await tester.tap(
        find.byTooltip(l10nEn.sectionOptionsLabel(l10nEn.activityLabel)),
      );
      await _settle(tester);
      await tester.tap(find.text(l10nEn.dialogCopyLabel));
    },
    'an activity': (tester) async {
      await tester.longPress(
        find.byIcon(PhysicalActivityFixtures.vigorousRunning.displayIcon),
      );
      await _settle(tester);
      await tester.tap(find.text(l10nEn.dialogCopyLabel.toUpperCase()));
    },
  };

  for (final MapEntry(key: name, value: copy) in copies.entries) {
    testWidgets('copying $name works, and after a switch copies nothing and '
        'says so', (tester) async {
      app = await _App.open(today, yesterday);
      await app.loadIn(tester);
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_page(const DiaryPage()));
      await _settle(tester);
      await tester.fling(
        find.byType(DayInfoWidget),
        const Offset(400, 0),
        1500,
      );
      await _settle(tester);
      expect(find.text('Egg'), findsOneWidget);
      final before = app.contentsOf(app.first);
      final other = app.contentsOf(app.second);

      await app.switchToSecond();
      await copy(tester);
      await _settle(tester);

      expect(app.contentsOf(app.second), other);
      expect(app.contentsOf(app.first), before);
      expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
      ScaffoldMessenger.of(
        tester.element(find.byType(DiaryPage)),
      ).removeCurrentSnackBar();

      app.db.active = app.first;
      app.diaryDay.add(LoadCalendarDayEvent(yesterday));
      await _settle(tester);
      await copy(tester);
      await _settle(tester);

      expect(app.contentsOf(app.first), hasLength(before.length + 1));
      expect(app.contentsOf(app.second), other);
      expect(find.byType(SnackBar), findsNothing);
    });
  }
}

Widget _page(Widget child) => ChangeNotifierProvider<EnergyUnitProvider>(
  create: (_) => EnergyUnitProvider(),
  child: MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.supportedLocales,
    home: Scaffold(body: child),
  ),
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Hands out the boxes of the [active] profile, as the real provider does.
class _TwoProfilesDb extends HiveDBProvider {
  FakeHiveDBProvider active;

  _TwoProfilesDb(this.active);

  @override
  Box<ConfigDBO> get configBox => active.configBox;
  @override
  Box<ConfigDBO> get appConfigBox => active.appConfigBox;
  @override
  Box<IntakeDBO> get intakeBox => active.intakeBox;
  @override
  Box<UserActivityDBO> get userActivityBox => active.userActivityBox;
  @override
  Box<UserDBO> get userBox => active.userBox;
  @override
  Box<TrackedDayDBO> get trackedDayBox => active.trackedDayBox;
  @override
  Box<WaterIntakeDBO> get waterIntakeBox => active.waterIntakeBox;
  @override
  Box<FastingSessionDBO> get fastingBox => active.fastingBox;
}

/// Home, the Diary and a fasting timer on real storage of two profiles.
///
/// Each profile has a toast of 100 kcal and a ride of 320 kcal today, on a
/// row of 500 kcal of 2320, an egg and a run yesterday, a glass of water and
/// a running fast.
class _App {
  final FakeHiveDBProvider first;
  final FakeHiveDBProvider second;
  final _TwoProfilesDb db;
  final DateTime today;
  late final HomeBloc home;
  late final CalendarDayBloc diaryDay;
  late final FastingBloc fasting;
  late final UndoIntakeUsecase undo;

  /// What the pages show of today, read when they were loaded.
  late IntakeEntity shownIntake;
  late UserActivityEntity shownActivity;

  static var _boxTag = 0;

  _App._(this.first, this.second, this.today) : db = _TwoProfilesDb(first);

  static Future<_App> open(DateTime today, DateTime yesterday) async {
    final app = _App._(
      await _profile(today, yesterday),
      await _profile(today, yesterday),
      today,
    );
    final db = app.db;

    final configs = ConfigRepository(ConfigDataSource(db));
    final users = UserRepository(UserDataSource(db));
    final intakes = IntakeRepository(IntakeDataSource(db));
    final activities = UserActivityRepository(UserActivityDataSource(db));
    final days = TrackedDayRepository(TrackedDayDataSource(db));
    final water = WaterIntakeRepository(WaterIntakeDataSource(db));
    final fasts = FastingRepository(FastingDataSource(db));

    final getConfig = GetConfigUsecase(configs);
    final addConfig = AddConfigUsecase(configs);
    final getUser = GetUserUsecase(users);
    final getIntake = GetIntakeUsecase(
      intakes,
      RecipeRepository(_NoRecipes()),
      HiddenRecentDataSource(db),
    );
    final deleteIntake = DeleteIntakeUsecase(intakes);
    final updateIntake = UpdateIntakeUsecase(intakes);
    final getActivity = GetUserActivityUsecase(activities);
    final deleteActivity = DeleteUserActivityUsecase(activities, configs);
    final updateActivity = UpdateUserActivityUsecase(activities, getUser);
    final getDay = GetTrackedDayUsecase(days);
    final addDay = AddTrackedDayUsecase(days);
    final kcalGoal = GetKcalGoalUsecase(users, configs, activities);
    final macroGoal = GetMacroGoalUsecase(configs);

    app.home = HomeBloc(
      getConfig,
      addConfig,
      getIntake,
      deleteIntake,
      updateIntake,
      getActivity,
      deleteActivity,
      addDay,
      kcalGoal,
      macroGoal,
      updateActivity,
      getUser,
      GetWaterIntakeUsecase(water),
      AddWaterIntakeUsecase(water),
      DeleteWaterIntakeUsecase(water),
      calorieWidgetStore: _NoWidget(),
    );
    app.diaryDay = CalendarDayBloc(
      getActivity,
      getIntake,
      deleteIntake,
      deleteActivity,
      getDay,
      addDay,
      updateIntake,
      updateActivity,
      getConfig,
      addConfig,
    );
    app.fasting = FastingBloc(
      getConfig,
      GetActiveFastingSessionUseCase(fasts),
      StartFastingUseCase(fasts),
      CancelFastingUseCase(fasts),
      CompleteFastingUseCase(fasts),
      AcknowledgeFastingWarningUseCase(configs),
    );
    app.undo = UndoIntakeUsecase(getIntake, deleteIntake, addDay);
    app.shownIntake = await _toastOf(intakes);
    app.shownActivity = (await activities.getUserActivityById('ride'))!;

    locator
      ..registerSingleton<HomeBloc>(app.home)
      ..registerSingleton<CalendarDayBloc>(app.diaryDay)
      ..registerSingleton<DiaryBloc>(DiaryBloc(getDay, getConfig, getIntake))
      ..registerSingleton<TrendsBloc>(_NoTrends())
      ..registerSingleton<GetUserUsecase>(getUser)
      ..registerSingleton<GetProfilesUsecase>(_OneProfile())
      ..registerFactory<MealDetailBloc>(
        () => MealDetailBloc(
          AddIntakeUsecase(intakes),
          addDay,
          kcalGoal,
          macroGoal,
          getDay,
          _NoProducts(),
          _NoCache(),
          deleteIntake: deleteIntake,
          addIntakes: AddIntakesUsecase(intakes),
        ),
      )
      ..registerFactory<ActivityDetailBloc>(
        () => ActivityDetailBloc(
          getUser,
          AddUserActivityUsecase(activities),
          addDay,
          kcalGoal,
          macroGoal,
          _NoAddTemplate(),
          _NoTemplates(),
          addUserActivities: AddUserActivitiesUsecase(activities),
          getTrackedDay: getDay,
          deleteUserActivity: deleteActivity,
        ),
      );
    return app;
  }

  static Future<IntakeEntity> _toastOf(IntakeRepository intakes) async =>
      (await intakes.getIntakeById('toast'))!;

  static Future<FakeHiveDBProvider> _profile(
    DateTime today,
    DateTime yesterday,
  ) async {
    final tag = _boxTag++;
    Future<Box<T>> box<T>(String name) =>
        Hive.openBox<T>('switch_writes_${name}_$tag', bytes: Uint8List(0));
    final db = FakeHiveDBProvider(
      configBox: await box<ConfigDBO>('config'),
      intakeBox: await box<IntakeDBO>('intake'),
      userActivityBox: await box<UserActivityDBO>('activity'),
      userBox: await box<UserDBO>('user'),
      trackedDayBox: await box<TrackedDayDBO>('day'),
      waterIntakeBox: await box<WaterIntakeDBO>('water'),
      fastingBox: await box<FastingSessionDBO>('fasting'),
    );
    final configs = ConfigDataSource(db);
    await configs.initializeConfig();
    await ConfigRepository(configs).setFastingWarningAcknowledged(true);
    await UserDataSource(db).saveUserData(
      UserDBO.fromUserEntity(
        UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
      ),
    );
    final intakes = IntakeRepository(IntakeDataSource(db));
    await intakes.addIntake(_food('toast', 'Toast', today));
    await intakes.addIntake(_food('egg', 'Egg', yesterday));
    final activities = UserActivityRepository(UserActivityDataSource(db));
    await activities.addUserActivity(
      UserActivityEntity(
        'ride',
        30,
        320,
        today,
        PhysicalActivityFixtures.moderateBicycling,
      ),
    );
    await activities.addUserActivity(
      UserActivityEntity(
        'run',
        30,
        460,
        yesterday,
        PhysicalActivityFixtures.vigorousRunning,
      ),
    );
    await db.trackedDayBox.put(
      today.toParsedDay(),
      TrackedDayDBO(
        day: today,
        calorieGoal: 2320,
        caloriesTracked: 500,
        carbsGoal: 300,
        carbsTracked: 50,
        fatGoal: 100,
        fatTracked: 50,
        proteinGoal: 100,
        proteinTracked: 50,
      ),
    );
    final now = DateTime.now();
    await db.waterIntakeBox.put(
      'glass',
      WaterIntakeDBO(id: 'glass', dateTime: now, amountMl: 300),
    );
    await db.fastingBox.put(
      'fast',
      FastingSessionDBO(
        id: 'fast',
        startedAt: now.subtract(const Duration(hours: 1)),
        targetDurationMinutes: 16 * 60,
      ),
    );
    return db;
  }

  Future<void> switchToSecond() =>
      withProfileSwitchLock(() async => db.active = second);

  /// Loads the pages, as opening them or a finished switch does.
  Future<void> load() async {
    home.add(const LoadItemsEvent());
    diaryDay.add(LoadCalendarDayEvent(today));
    fasting.add(const FastingLoadRequested());
    await pumpEventQueue(times: 200);
    expect(home.state, isA<HomeLoadedState>());
    expect(diaryDay.state, isA<CalendarDayLoaded>());
    expect(fasting.state, isA<FastingActive>());
  }

  /// [load] for a widget test, whose clock only [tester] moves. Without the
  /// fast: its timer would outlive the test.
  Future<void> loadIn(WidgetTester tester) async {
    home.add(const LoadItemsEvent());
    diaryDay.add(LoadCalendarDayEvent(today));
    await _settle(tester);
    expect(home.state, isA<HomeLoadedState>());
    expect(diaryDay.state, isA<CalendarDayLoaded>());
  }

  TrackedDayDBO rowOf(FakeHiveDBProvider profile) =>
      profile.trackedDayBox.get(today.toParsedDay())!;

  Map<String?, IntakeTypeEntity> mealsOf(
    FakeHiveDBProvider profile,
    DateTime day,
  ) => {
    for (final dbo in profile.intakeBox.values)
      if (DateUtils.isSameDay(dbo.dateTime, day))
        dbo.meal.name: IntakeEntity.fromIntakeDBO(dbo).type,
  };

  /// Everything [profile] has stored that the pages can change.
  List<String> contentsOf(FakeHiveDBProvider profile) => [
    for (final i in profile.intakeBox.values)
      'intake ${i.id} ${i.amount} ${i.type} ${i.dateTime}',
    for (final a in profile.userActivityBox.values)
      'activity ${a.id} ${a.duration} ${a.burnedKcal} ${a.date}',
    for (final d in profile.trackedDayBox.values)
      'day ${d.day} ${d.caloriesTracked}/${d.calorieGoal} '
          '${d.carbsTracked}/${d.carbsGoal} ${d.fatTracked}/${d.fatGoal} '
          '${d.proteinTracked}/${d.proteinGoal}',
    for (final w in profile.waterIntakeBox.values) 'water ${w.id}',
    for (final f in profile.fastingBox.values)
      'fast ${f.id} ${f.cancelledAt} ${f.completedAt}',
  ];

  Future<void> close() async {
    await home.close();
    await diaryDay.close();
    await fasting.close();
  }
}

/// 100 g of 100 kcal, with 10 g of each macro.
IntakeEntity _food(String id, String name, DateTime day) => IntakeEntity(
  id: id,
  unit: 'g',
  amount: 100,
  type: IntakeTypeEntity.breakfast,
  meal: MealEntity(
    code: null,
    name: name,
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: 100,
    servingUnit: 'g',
    servingSize: null,
    nutriments: MealNutrimentsEntity(
      energyKcal100: 100,
      carbohydrates100: 10,
      fat100: 10,
      proteins100: 10,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceEntity.custom,
  ),
  dateTime: day,
);

class _NoContext extends Fake implements BuildContext {}

class _NoRecipes extends Fake implements RecipeDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _NoProducts extends Fake implements ProductsRepository {}

class _NoCache extends Fake implements RemoteSearchCacheDataSource {}

class _NoAddTemplate extends Fake implements AddCustomActivityTemplateUsecase {}

class _NoTemplates extends Fake implements GetCustomActivityTemplatesUsecase {}

class _OneProfile extends Fake implements GetProfilesUsecase {
  @override
  List<ProfileEntity> getProfiles() => const [];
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

/// Water also reloads Trends.
class _NoTrends extends Fake implements TrendsBloc {
  @override
  void add(TrendsEvent event) {}
}
