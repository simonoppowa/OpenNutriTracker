import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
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
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_card.dart';
import 'package:opennutritracker/core/presentation/widgets/delete_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_activity_dialog.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/physical_activity_entity_fixtures.dart';
import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_get_profiles.dart';
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/fake_kept_barcodes.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/no_weight_export.dart';
import '../../helpers/test_l10n.dart';

/// Fails while [failing], as a full disk makes a write fail.
class _DeleteActivity extends DeleteUserActivityUsecase {
  _DeleteActivity(super.activities, super.configs);

  bool failing = false;

  @override
  Future<UserActivityEntity?> deleteUserActivity(
    UserActivityEntity activityEntity,
  ) async {
    if (failing) throw const FormatException('disk full');
    return super.deleteUserActivity(activityEntity);
  }
}

class _FakeFastingBloc extends Fake implements FastingBloc {
  @override
  FastingState get state => FastingInitial();

  @override
  Stream<FastingState> get stream => const Stream.empty();

  @override
  void add(FastingEvent event) {}

  @override
  Future<void> close() async {}
}

class _FakeImportWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  Future<int> importIfDue() async => 0;
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

/// On Home an activity could only be deleted by dragging it to the bin, which
/// a screen reader can't do. The dialog a tap opens now has a Delete button,
/// as the one of a food has. On the real store, on both pages that open it.
void main() {
  final today = DateUtils.dateOnly(DateTime.now());
  final tomorrow = DateUtils.addDaysToDate(today, 1);
  var boxTag = 0;
  late FakeHiveDBProvider db;
  late _DeleteActivity deleteActivity;

  setUpAll(registerHiveAdaptersOnce);

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await locator.reset();
  });

  /// Today has one ride of 150 kcal, which its goal of 2150 kcal includes.
  Future<void> setUpStore() async {
    DayBoundaryCalc.clock = () => today.add(const Duration(hours: 12));
    final tag = boxTag++;
    Future<Box<T>> box<T>(String name) =>
        Hive.openBox<T>('dialog_delete_${name}_$tag', bytes: Uint8List(0));
    db = FakeHiveDBProvider(
      configBox: await box<ConfigDBO>('config'),
      intakeBox: await box<IntakeDBO>('intake'),
      userActivityBox: await box<UserActivityDBO>('activity'),
      userBox: await box<UserDBO>('user'),
      trackedDayBox: await box<TrackedDayDBO>('day'),
      waterIntakeBox: await box<WaterIntakeDBO>('water'),
    );
    final configSource = ConfigDataSource(db);
    await configSource.initializeConfig();
    await configSource.setConfigDisclaimer(true);
    await UserDataSource(db).saveUserData(
      UserDBO.fromUserEntity(
        UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
      ),
    );
    final configs = ConfigRepository(configSource);
    final users = UserRepository(UserDataSource(db));
    final intakes = IntakeRepository(IntakeDataSource(db));
    final activities = UserActivityRepository(UserActivityDataSource(db));
    final days = TrackedDayRepository(TrackedDayDataSource(db));
    final water = WaterIntakeRepository(WaterIntakeDataSource(db));

    await activities.addUserActivity(
      UserActivityEntity(
        'ride',
        30,
        150,
        today,
        PhysicalActivityFixtures.moderateBicycling,
      ),
    );
    await db.trackedDayBox.put(
      today.toParsedDay(),
      TrackedDayDBO(
        day: today,
        calorieGoal: 2150,
        caloriesTracked: 0,
        carbsGoal: 250,
        carbsTracked: 0,
        fatGoal: 70,
        fatTracked: 0,
        proteinGoal: 100,
        proteinTracked: 0,
      ),
    );

    final getConfig = GetConfigUsecase(configs);
    final addConfig = AddConfigUsecase(configs);
    final getUser = GetUserUsecase(users);
    final getIntake = GetIntakeUsecase(
      intakes,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    final deleteIntake = DeleteIntakeUsecase(intakes);
    final updateIntake = UpdateIntakeUsecase(intakes);
    final getActivity = GetUserActivityUsecase(activities);
    final updateActivity = UpdateUserActivityUsecase(activities, getUser);
    final getDay = GetTrackedDayUsecase(days);
    final addDay = AddTrackedDayUsecase(days);
    deleteActivity = _DeleteActivity(activities, configs);
    locator
      ..registerSingleton<HomeBloc>(
        HomeBloc(
          getConfig,
          addConfig,
          getIntake,
          deleteIntake,
          updateIntake,
          getActivity,
          deleteActivity,
          addDay,
          GetKcalGoalUsecase(users, configs, activities),
          GetMacroGoalUsecase(configs),
          updateActivity,
          getUser,
          GetWaterIntakeUsecase(water),
          AddWaterIntakeUsecase(water),
          DeleteWaterIntakeUsecase(water),
        ),
      )
      ..registerSingleton<DiaryBloc>(DiaryBloc(getDay, getConfig, getIntake))
      ..registerSingleton<CalendarDayBloc>(
        CalendarDayBloc(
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
        ),
      )
      ..registerSingleton<ImportWorkoutsUsecase>(_FakeImportWorkouts())
      ..registerSingleton<ExportWeightsToHealthUsecase>(NoWeightExport())
      ..registerSingleton<KeptBarcodeRepository>(FakeKeptBarcodeRepository())
      ..registerFactory<FastingBloc>(_FakeFastingBloc.new)
      ..registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new)
      ..registerFactory<ActivityDetailBloc>(_FakeActivityDetailBloc.new)
      ..registerFactory<GetProfilesUsecase>(() => FakeGetProfiles(1));
  }

  // Not pumpAndSettle: the pages can hold animations that never end.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  double goalOf(DateTime day) =>
      db.trackedDayBox.get(day.toParsedDay())!.calorieGoal;

  Finder deleteButton() => find.bySemanticsIdentifier('edit-activity-delete');

  for (final (name, page) in const [
    ('Home', HomePage()),
    ('the Diary', DiaryPage()),
  ]) {
    group(name, () {
      Future<void> open(WidgetTester tester) async {
        await setUpStore();
        tester.view.physicalSize = const Size(1080, 4000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ChangeNotifierProvider(
            create: (_) => EnergyUnitProvider(),
            child: MaterialApp(
              localizationsDelegates: S.localizationsDelegates,
              supportedLocales: S.supportedLocales,
              home: Scaffold(body: page),
            ),
          ),
        );
        await settle(tester);
      }

      Future<void> openDialog(WidgetTester tester) async {
        await open(tester);
        await tester.tap(find.byType(ActivityCard));
        await settle(tester);
        expect(find.byType(EditActivityDialog), findsOneWidget);
      }

      Future<void> tapOk(WidgetTester tester) async {
        await tester.tap(find.text(l10nEn.dialogOKLabel));
        await settle(tester);
      }

      testWidgets('an activity can be deleted with a screen reader', (
        tester,
      ) async {
        await open(tester);

        Future<void> activate(FinderBase<SemanticsNode> node) async {
          tester.semantics.tap(node);
          await settle(tester);
        }

        await activate(find.semantics.byLabel(RegExp('bicycling')));
        await activate(find.semantics.byLabel(l10nEn.dialogDeleteLabel));
        expect(find.byType(DeleteDialog), findsOneWidget);
        await activate(find.semantics.byLabel(l10nEn.dialogOKLabel));

        expect(db.userActivityBox.isEmpty, isTrue);
        expect(goalOf(today), 2000);
        expect(find.byType(ActivityCard), findsNothing);
        expect(find.text(l10nEn.itemDeletedSnackbar), findsOneWidget);
      });

      testWidgets('Delete asks first, and Cancel keeps the activity', (
        tester,
      ) async {
        await openDialog(tester);
        await tester.tap(deleteButton());
        await settle(tester);

        expect(find.byType(EditActivityDialog), findsNothing);
        expect(find.byType(DeleteDialog), findsOneWidget);
        await tester.tap(find.text(l10nEn.dialogCancelLabel));
        await settle(tester);

        expect(db.userActivityBox.values.single.duration, 30);
        expect(goalOf(today), 2150);
        expect(find.byType(ActivityCard), findsOneWidget);
        expect(find.text(l10nEn.itemDeletedSnackbar), findsNothing);
        expect(find.text(l10nEn.itemUpdatedSnackbar), findsNothing);
      });

      testWidgets('a failed delete keeps the activity and its goal, and a '
          'second try deletes it', (tester) async {
        await open(tester);
        deleteActivity.failing = true;
        // What the tap starts runs in this zone to its end. The page does not
        // catch the failure, as with its other deletes; were it to, this list
        // would stay empty.
        final unhandled = <Object>[];
        await runZonedGuarded(
          () => tester.tap(find.byType(ActivityCard)),
          (error, _) => unhandled.add(error),
        );
        await settle(tester);
        await tester.tap(deleteButton());
        await settle(tester);
        await tapOk(tester);
        expect(unhandled, everyElement(isFormatException));

        expect(db.userActivityBox.length, 1);
        expect(goalOf(today), 2150);
        expect(find.byType(ActivityCard), findsOneWidget);
        expect(find.text(l10nEn.itemDeletedSnackbar), findsNothing);

        deleteActivity.failing = false;
        await tester.tap(find.byType(ActivityCard));
        await settle(tester);
        await tester.tap(deleteButton());
        await settle(tester);
        await tapOk(tester);

        expect(db.userActivityBox.isEmpty, isTrue);
        expect(goalOf(today), 2000);
      });

      testWidgets('tapping Delete and OK twice asks once and deletes once', (
        tester,
      ) async {
        await openDialog(tester);
        await tester.tap(deleteButton());
        await tester.tap(deleteButton(), warnIfMissed: false);
        await settle(tester);
        expect(find.byType(DeleteDialog), findsOneWidget);

        await tester.tap(find.text(l10nEn.dialogOKLabel));
        await tester.tap(find.text(l10nEn.dialogOKLabel), warnIfMissed: false);
        await settle(tester);

        expect(find.byWidget(page), findsOneWidget);
        expect(find.byType(DeleteDialog), findsNothing);
        expect(db.userActivityBox.isEmpty, isTrue);
        expect(goalOf(today), 2000, reason: 'lowered once');
        expect(find.text(l10nEn.itemDeletedSnackbar), findsOneWidget);
      });

      testWidgets('Delete still works when midnight passes behind the dialog', (
        tester,
      ) async {
        await openDialog(tester);
        // The page reloads, as on a resume, and no longer lists the ride.
        DayBoundaryCalc.clock = () => tomorrow.add(const Duration(minutes: 30));
        locator<HomeBloc>().add(const LoadItemsEvent());
        locator<DiaryBloc>().add(const LoadDiaryYearEvent());
        await settle(tester);
        expect(find.byType(ActivityCard), findsNothing);

        await tester.tap(deleteButton());
        await settle(tester);
        expect(find.byType(DeleteDialog), findsOneWidget);
        await tapOk(tester);

        expect(db.userActivityBox.isEmpty, isTrue);
        // Home takes the energy off the day that is today now, however an
        // activity is deleted there; #1935 changes that.
        if (page is DiaryPage) {
          expect(goalOf(today), 2000);
          expect(db.trackedDayBox.length, 1);
        }
      });
    });
  }

  // The keyboard leaves about half of a small phone.
  for (final keyboard in [0.0, 260.0]) {
    testWidgets('Delete is in reach at 320 px with large German text and a '
        'keyboard of $keyboard', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      double? result;
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => EnergyUnitProvider(),
          child: MaterialApp(
            locale: const Locale('de'),
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async => result = await showDialog<double>(
                  context: context,
                  builder: (_) => EditActivityDialog(
                    activityEntity: UserActivityEntity(
                      'ride',
                      30,
                      150,
                      today,
                      PhysicalActivityFixtures.moderateBicycling,
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      for (final label in ['LÖSCHEN', 'OK', 'ABBRECHEN']) {
        final button = tester.getRect(find.widgetWithText(TextButton, label));
        expect(button.left, greaterThanOrEqualTo(0));
        expect(button.right, lessThanOrEqualTo(320));
      }
      await tester.ensureVisible(find.text('LÖSCHEN'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('LÖSCHEN'));
      await tester.pumpAndSettle();
      expect(result, EditActivityDialog.deleteResult);
    });
  }
}
