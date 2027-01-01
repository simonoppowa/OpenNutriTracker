import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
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
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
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
import 'package:opennutritracker/core/domain/usecase/move_intake_totals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_card.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_activity_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_date_time_field.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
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
import '../../helpers/no_health_export.dart';
import '../../helpers/test_l10n.dart';

/// The boxes of two profiles, so that a switch swaps what a write reaches.
class _TwoProfilesDb extends FakeHiveDBProvider {
  final Box<IntakeDBO> otherIntakeBox;
  final Box<TrackedDayDBO> otherTrackedDayBox;
  final Box<UserActivityDBO> otherActivityBox;
  bool switched = false;

  _TwoProfilesDb({
    super.configBox,
    super.intakeBox,
    super.trackedDayBox,
    super.userActivityBox,
    required this.otherIntakeBox,
    required this.otherTrackedDayBox,
    required this.otherActivityBox,
  });

  @override
  Box<IntakeDBO> get intakeBox => switched ? otherIntakeBox : super.intakeBox;

  @override
  Box<TrackedDayDBO> get trackedDayBox =>
      switched ? otherTrackedDayBox : super.trackedDayBox;

  @override
  Box<UserActivityDBO> get userActivityBox =>
      switched ? otherActivityBox : super.userActivityBox;
}

/// What fails. The day's totals fail on their second write, after the entry
/// and the calories were written.
enum _Fails { nothing, entry, day }

class _Faults {
  _Fails now = _Fails.nothing;

  /// Holds the write that fails open, as a slow disk would.
  Completer<void>? gate;

  Future<void> hit(_Fails what) async {
    if (now != what) return;
    await gate?.future;
    throw StateError('disk full');
  }
}

/// A write that fails leaves the record Hive caches as the edit made it, so
/// these fail after the real write.
class _Intakes extends IntakeDataSource {
  final _Faults faults;
  _Intakes(super.db, this.faults);

  @override
  Future<IntakeDBO?> updateIntake(
    String intakeId,
    Map<String, dynamic> fields,
  ) async {
    final updated = await super.updateIntake(intakeId, fields);
    await faults.hit(_Fails.entry);
    return updated;
  }

  @override
  Future<void> deleteIntakeFromId(String intakeId) async {
    await faults.hit(_Fails.entry);
    await super.deleteIntakeFromId(intakeId);
  }
}

class _Activities extends UserActivityDataSource {
  final _Faults faults;
  _Activities(super.db, this.faults);

  @override
  Future<UserActivityDBO?> updateUserActivity(
    String id,
    double newDuration,
    double newBurnedKcal, {
    double? userKcal,
    double? sourceReportedKcal,
  }) async {
    await faults.hit(_Fails.entry);
    return super.updateUserActivity(
      id,
      newDuration,
      newBurnedKcal,
      userKcal: userKcal,
      sourceReportedKcal: sourceReportedKcal,
    );
  }

  @override
  Future<void> deleteIntakeFromId(String activityId) async {
    await faults.hit(_Fails.entry);
    await super.deleteIntakeFromId(activityId);
  }
}

class _Days extends TrackedDayDataSource {
  final _Faults faults;
  _Days(super.db, this.faults);

  @override
  Future<void> addDayMacroTracked(
    DateTime day, {
    double? carbsAmount,
    double? fatAmount,
    double? proteinAmount,
  }) async {
    await super.addDayMacroTracked(
      day,
      carbsAmount: carbsAmount,
      fatAmount: fatAmount,
      proteinAmount: proteinAmount,
    );
    await faults.hit(_Fails.day);
  }

  @override
  Future<void> removeDayMacroTracked(
    DateTime day, {
    double? carbsAmount,
    double? fatAmount,
    double? proteinAmount,
  }) async {
    await super.removeDayMacroTracked(
      day,
      carbsAmount: carbsAmount,
      fatAmount: fatAmount,
      proteinAmount: proteinAmount,
    );
    await faults.hit(_Fails.day);
  }

  @override
  Future<void> addDayActivityMacroGoals(DateTime day, double burnedKcal) async {
    await super.addDayActivityMacroGoals(day, burnedKcal);
    await faults.hit(_Fails.day);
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

class _MacroGoal extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 250;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 70;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 100;
}

class _User extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getTodayEntries({
    int dayStartOffsetTotalMinutes = 0,
  }) async => const [];
}

class _AddWater extends Fake implements AddWaterIntakeUsecase {}

class _DeleteWater extends Fake implements DeleteWaterIntakeUsecase {}

class _NoWidget extends Fake implements CalorieWidgetStore {
  @override
  int get generation => 0;

  @override
  Future<void> write(
    CalorieWidgetSnapshot snapshot,
    CalorieWidgetLabels labels, {
    int? generation,
  }) async {}
}

class _NoWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  Future<int> importIfDue() async => 0;
}

class _MealDetail extends Fake implements MealDetailBloc {}

class _ActivityDetail extends Fake implements ActivityDetailBloc {}

class _NoFast extends Fake implements FastingBloc {
  @override
  FastingState get state => FastingInitial();

  @override
  Stream<FastingState> get stream => const Stream.empty();

  @override
  void add(FastingEvent event) {}

  @override
  Future<void> close() async {}
}

/// 200 kcal per 100 g.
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

/// Deleting or editing a logged food or activity on Home and in the Diary
/// stores the entry and its day together or not at all, and one that failed
/// says so.
void main() {
  var boxTag = 0;

  late _TwoProfilesDb db;
  late _Faults faults;
  late DateTime today;

  setUpAll(registerHiveAdaptersOnce);

  tearDown(() async => locator.reset());

  Future<Box<T>> openBox<T>(String name) =>
      Hive.openBox<T>('entry_change_${name}_${boxTag++}', bytes: Uint8List(0));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Widget app(Widget page) => ChangeNotifierProvider(
    create: (_) => EnergyUnitProvider(),
    child: MaterialApp(
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      home: Scaffold(body: page),
    ),
  );

  TrackedDayDBO row() => TrackedDayDBO(
    day: today,
    calorieGoal: 2150,
    caloriesTracked: 200,
    carbsGoal: 270,
    carbsTracked: 40,
    fatGoal: 75,
    fatTracked: 2,
    proteinGoal: 105,
    proteinTracked: 6,
  );

  /// Opens [page] on a day that lists a toast of 200 kcal and a ride of 150
  /// kcal. The other profile has a day of its own and no entries.
  Future<void> open(WidgetTester tester, Widget page) async {
    db = _TwoProfilesDb(
      configBox: await openBox<ConfigDBO>('config'),
      intakeBox: await openBox<IntakeDBO>('intake'),
      trackedDayBox: await openBox<TrackedDayDBO>('day'),
      userActivityBox: await openBox<UserActivityDBO>('activity'),
      otherIntakeBox: await openBox<IntakeDBO>('other_intake'),
      otherTrackedDayBox: await openBox<TrackedDayDBO>('other_day'),
      otherActivityBox: await openBox<UserActivityDBO>('other_activity'),
    );
    faults = _Faults();
    final configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();
    final config = ConfigRepository(configDataSource);
    await AddConfigUsecase(config).setConfigDisclaimer(true);
    final now = DateTime.now();
    today = DateTime(now.year, now.month, now.day);

    final intakes = IntakeRepository(_Intakes(db, faults));
    final activities = UserActivityRepository(_Activities(db, faults));
    final days = TrackedDayRepository(_Days(db, faults));
    await intakes.addIntake(
      IntakeEntity(
        id: 'toast',
        unit: 'g',
        amount: 100,
        type: IntakeTypeEntity.breakfast,
        meal: _toast,
        dateTime: today,
      ),
    );
    await activities.addUserActivity(
      UserActivityEntity(
        'ride',
        30,
        150,
        today,
        PhysicalActivityFixtures.moderateBicycling,
      ),
    );
    await db.trackedDayBox.put(today.toParsedDay(), row());
    await db.otherTrackedDayBox.put(today.toParsedDay(), row());

    final getConfig = GetConfigUsecase(config);
    final getIntake = GetIntakeUsecase(
      intakes,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    final getTrackedDay = GetTrackedDayUsecase(days);
    final getActivity = GetUserActivityUsecase(activities);
    final deleteIntake = DeleteIntakeUsecase(intakes);
    final deleteActivity = DeleteUserActivityUsecase(activities, config);
    final updateIntake = UpdateIntakeUsecase(intakes);
    final updateActivity = UpdateUserActivityUsecase(activities, _User());
    final addTrackedDay = AddTrackedDayUsecase(days);
    final moveTotals = MoveIntakeTotalsUsecase(
      addTrackedDay,
      getConfig,
      _KcalGoal(),
      _MacroGoal(),
    );
    locator
      ..registerSingleton<HomeBloc>(
        HomeBloc(
          getConfig,
          AddConfigUsecase(config),
          getIntake,
          deleteIntake,
          updateIntake,
          getActivity,
          deleteActivity,
          addTrackedDay,
          _KcalGoal(),
          _MacroGoal(),
          updateActivity,
          _User(),
          _NoWater(),
          _AddWater(),
          _DeleteWater(),
          calorieWidgetStore: _NoWidget(),
          moveIntakeTotals: moveTotals,
        ),
      )
      ..registerSingleton<DiaryBloc>(
        DiaryBloc(getTrackedDay, getConfig, getIntake),
      )
      ..registerSingleton<CalendarDayBloc>(
        CalendarDayBloc(
          getActivity,
          getIntake,
          deleteIntake,
          deleteActivity,
          getTrackedDay,
          addTrackedDay,
          updateIntake,
          updateActivity,
          getConfig,
          AddConfigUsecase(config),
          moveIntakeTotals: moveTotals,
        ),
      )
      ..registerSingleton<ImportWorkoutsUsecase>(_NoWorkouts())
      ..registerSingleton<ExportDiaryToHealthUsecase>(NoHealthExport())
      ..registerSingleton<KeptBarcodeRepository>(FakeKeptBarcodeRepository())
      ..registerSingleton<MealDetailBloc>(_MealDetail())
      ..registerSingleton<ActivityDetailBloc>(_ActivityDetail())
      ..registerSingleton<GetProfilesUsecase>(FakeGetProfiles(1))
      ..registerFactory<FastingBloc>(_NoFast.new);

    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(page));
    await settle(tester);
    expect(find.text('Toast'), findsOneWidget);
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await settle(tester);
  }

  Future<void> askToDelete(WidgetTester tester, Finder entry) async {
    await tester.ensureVisible(entry);
    await tester.longPress(entry);
    await settle(tester);
  }

  Future<void> askToDeleteFood(WidgetTester tester, bool home) async {
    if (!home) return askToDelete(tester, find.text('Toast'));
    // A long press on Home picks the card up, so the dialog has the button.
    await tester.tap(find.text('Toast'));
    await settle(tester);
    await tester.tap(find.bySemanticsIdentifier('edit-item-delete'));
    await settle(tester);
  }

  Future<void> dragToBin(WidgetTester tester, Finder entry) async {
    // A message would lie over the bin.
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    await tester.ensureVisible(entry);
    final drag = await tester.startGesture(tester.getCenter(entry));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await drag.moveTo(tester.getCenter(find.byIcon(Icons.delete_rounded)));
    await tester.pump(const Duration(milliseconds: 100));
    await drag.up();
    await settle(tester);
  }

  Future<void> askToDeleteRide(WidgetTester tester, bool home) => home
      ? dragToBin(tester, find.byType(ActivityCard))
      : askToDelete(tester, find.byType(ActivityCard));

  Future<void> enterNewAmount(WidgetTester tester, bool home) async {
    await tester.tap(find.text('Toast'));
    await settle(tester);
    await tester.enterText(
      find.descendant(
        of: find.byType(EditDialog),
        matching: find.byType(TextFormField),
      ),
      '50',
    );
  }

  Future<void> enterNewDuration(WidgetTester tester, bool home) async {
    await tester.tap(find.byType(ActivityCard));
    await settle(tester);
    await tester.enterText(
      find.descendant(
        of: find.byType(EditActivityDialog),
        matching: find.byType(TextFormField),
      ),
      '60',
    );
  }

  List<double?> dayOf(Box<TrackedDayDBO> box) {
    final day = box.get(today.toParsedDay())!;
    return [
      day.calorieGoal,
      day.caloriesTracked,
      day.carbsGoal,
      day.carbsTracked,
      day.fatGoal,
      day.fatTracked,
      day.proteinGoal,
      day.proteinTracked,
    ];
  }

  void expectNothingChanged() {
    final intake = db.intakeBoxOfFirst.values.single;
    expect((intake.id, intake.amount), ('toast', 100));
    final activity = db.activityBoxOfFirst.values.single;
    expect(
      (activity.id, activity.duration, activity.burnedKcal),
      ('ride', 30, 150),
    );
    expect(dayOf(db.dayBoxOfFirst), [2150, 200, 270, 40, 75, 2, 105, 6]);
    expect(dayOf(db.otherTrackedDayBox), [2150, 200, 270, 40, 75, 2, 105, 6]);
    expect(db.otherIntakeBox.values, isEmpty);
    expect(db.otherActivityBox.values, isEmpty);
  }

  final failed = find.text(l10nEn.customMealsChangeFailedSnackbar);

  for (final home in [true, false]) {
    final where = home ? 'Home' : 'the Diary';
    Widget page() => home ? const HomePage() : const DiaryPage();

    testWidgets('moving a food to yesterday on $where fails, then says where '
        'it went', (tester) async {
      final shown = page();
      await open(tester, shown);
      final yesterday = DateTime(today.year, today.month, today.day - 1);
      Future<void> moveToYesterday() async {
        await tester.tap(find.text('Toast'));
        await settle(tester);
        tester
            .widget<IntakeDateTimeField>(find.byType(IntakeDateTimeField))
            .onChanged(yesterday.add(const Duration(hours: 20)));
        await settle(tester);
        await confirm(tester);
      }

      faults.now = _Fails.day;
      await moveToYesterday();
      expect(tester.takeException(), isNull);
      expectNothingChanged();
      expect(failed, findsOneWidget);
      expect(find.text('Toast'), findsOneWidget);
      // The row made for the other day counts nothing.
      expect(db.trackedDayBox.get(yesterday.toParsedDay())!.caloriesTracked, 0);

      faults.now = _Fails.nothing;
      await moveToYesterday();
      expect(
        find.text(
          intakeEditedMessage(tester.element(find.byWidget(shown)), yesterday),
        ),
        findsOneWidget,
      );
      expect(find.text('Toast'), findsNothing);
      expect(dayOf(db.trackedDayBox), [2150, 0, 270, 0, 75, 0, 105, 0]);
      final moved = db.trackedDayBox.get(yesterday.toParsedDay())!;
      expect(moved.caloriesTracked, 200);
      expect(moved.carbsTracked, 40);
      expect(moved.fatTracked, 2);
      expect(moved.proteinTracked, 6);
    });

    for (final (what, prepare, done, expectStored) in [
      (
        'deleting a food',
        askToDeleteFood,
        l10nEn.itemDeletedSnackbar,
        () {
          expect(db.intakeBox.values, isEmpty);
          expect(dayOf(db.trackedDayBox), [2150, 0, 270, 0, 75, 0, 105, 0]);
          expect(find.text('Toast'), findsNothing);
        },
      ),
      (
        'editing a food',
        enterNewAmount,
        l10nEn.itemUpdatedSnackbar,
        () {
          expect(db.intakeBox.values.single.amount, 50);
          expect(dayOf(db.trackedDayBox), [2150, 100, 270, 20, 75, 1, 105, 3]);
        },
      ),
      (
        'deleting an activity',
        askToDeleteRide,
        // The bin on Home has no message of its own when it worked.
        home ? null : l10nEn.itemDeletedSnackbar,
        () {
          expect(db.userActivityBox.values, isEmpty);
          expect(db.trackedDayBox.values.single.calorieGoal, 2000);
          expect(db.trackedDayBox.values.single.carbsGoal, lessThan(270));
        },
      ),
      (
        'editing an activity',
        enterNewDuration,
        l10nEn.itemUpdatedSnackbar,
        () {
          final ride = db.userActivityBox.values.single;
          expect(ride.duration, 60);
          expect(
            db.trackedDayBox.values.single.calorieGoal,
            closeTo(2000 + ride.burnedKcal, 0.001),
          );
          expect(db.trackedDayBox.values.single.carbsGoal, isNot(270));
        },
      ),
    ]) {
      group('$what on $where', () {
        for (final fault in [_Fails.entry, _Fails.day]) {
          testWidgets('says so once and changes nothing when the '
              '${fault.name} cannot be written, and works when tried again', (
            tester,
          ) async {
            await open(tester, page());
            await prepare(tester, home);
            faults.now = fault;
            await confirm(tester);

            expect(tester.takeException(), isNull);
            expectNothingChanged();
            expect(find.byType(SnackBar), findsOneWidget);
            expect(failed, findsOneWidget);
            expect(find.text('Toast'), findsOneWidget);
            expect(find.byType(ActivityCard), findsOneWidget);

            faults.now = _Fails.nothing;
            await prepare(tester, home);
            await confirm(tester);
            expectStored();
            expect(failed, findsNothing);
            if (done == null) {
              expect(find.byType(SnackBar), findsNothing);
            } else {
              expect(find.text(done), findsOneWidget);
            }

            // Shown once: nothing else is waiting behind it.
            await tester.pump(const Duration(seconds: 5));
            await settle(tester);
            expect(find.byType(SnackBar), findsNothing);
          });
        }

        testWidgets('that waited behind a profile switch changes neither '
            'profile', (tester) async {
          await open(tester, page());
          await prepare(tester, home);
          final release = Completer<void>();
          // The lock is global: held on, it would hang the next tests.
          addTearDown(() {
            if (!release.isCompleted) release.complete();
          });
          final held = withTrackedDayLock(() => release.future);
          final switched = withProfileSwitchLock(
            () async => db.switched = true,
          );
          await confirm(tester);
          release.complete();
          await settle(tester);
          await held;
          await switched;

          expectNothingChanged();
          expect(failed, findsNothing);
        });

        testWidgets('that fails while a profile switch waits is put back in '
            'its own profile', (tester) async {
          await open(tester, page());
          await prepare(tester, home);
          final gate = Completer<void>();
          addTearDown(() {
            if (!gate.isCompleted) gate.complete();
          });
          faults
            ..now = _Fails.day
            ..gate = gate;
          await confirm(tester);
          final switched = withProfileSwitchLock(
            () async => db.switched = true,
          );
          await settle(tester);
          gate.complete();
          await settle(tester);
          await switched;

          expect(tester.takeException(), isNull);
          expectNothingChanged();
          expect(failed, findsOneWidget);
        });

        testWidgets('that is confirmed after a profile switch replaced the '
            'page changes neither profile', (tester) async {
          await open(tester, page());
          await prepare(tester, home);
          await withProfileSwitchLock(() async => db.switched = true);
          await tester.pumpWidget(app(const Text('Other profile')));
          await settle(tester);
          await confirm(tester);

          expect(tester.takeException(), isNull);
          expectNothingChanged();
        });
      });
    }
  }

  testWidgets('dragging a food to the bin on Home that fails says so', (
    tester,
  ) async {
    await open(tester, const HomePage());
    await dragToBin(tester, find.text('Toast'));
    faults.now = _Fails.day;
    await confirm(tester);

    expect(tester.takeException(), isNull);
    expectNothingChanged();
    expect(failed, findsOneWidget);
    expect(find.text('Toast'), findsOneWidget);
  });
}

extension on _TwoProfilesDb {
  T _first<T>(T Function() read) {
    final was = switched;
    switched = false;
    final value = read();
    switched = was;
    return value;
  }

  Box<IntakeDBO> get intakeBoxOfFirst => _first(() => intakeBox);
  Box<UserActivityDBO> get activityBoxOfFirst => _first(() => userActivityBox);
  Box<TrackedDayDBO> get dayBoxOfFirst => _first(() => trackedDayBox);
}
