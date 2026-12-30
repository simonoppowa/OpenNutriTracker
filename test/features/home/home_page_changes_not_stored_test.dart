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
import 'package:opennutritracker/core/domain/usecase/delete_intakes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_card.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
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
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/fake_kept_barcodes.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/no_weight_export.dart';
import '../../helpers/test_l10n.dart';

/// Real rows whose next write of a day's totals fails after changing the
/// cached record, as a `save()` that throws does.
class _FailingDays extends TrackedDayDataSource {
  bool failNext = false;

  _FailingDays(super.db);

  void _written() {
    if (!failNext) return;
    failNext = false;
    throw StateError('disk full');
  }

  @override
  Future<void> decreaseDayCaloriesTracked(
    DateTime day,
    double addCalories,
  ) async {
    await super.decreaseDayCaloriesTracked(day, addCalories);
    _written();
  }

  @override
  Future<void> reconcileCaloriesAndMacrosTracked(
    DateTime day,
    double calories,
    double carbs,
    double fat,
    double protein,
  ) async {
    await super.reconcileCaloriesAndMacrosTracked(
      day,
      calories,
      carbs,
      fat,
      protein,
    );
    _written();
  }
}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    dynamic userEntity,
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

class _FakeAddWater extends Fake implements AddWaterIntakeUsecase {}

class _FakeDeleteWater extends Fake implements DeleteWaterIntakeUsecase {}

class _FakeUpdateActivity extends Fake implements UpdateUserActivityUsecase {}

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

class _FakeImportWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  Future<int> importIfDue() async => 0;
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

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

/// 100 g of it are [kcal] kcal, with a tenth of that in each macro.
IntakeEntity _entry(String name, double kcal, DateTime day) => IntakeEntity(
  id: name,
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
      energyKcal100: kcal,
      carbohydrates100: kcal / 10,
      fat100: kcal / 10,
      proteins100: kcal / 10,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceEntity.custom,
  ),
  dateTime: day,
);

/// Home deletes a section in one step, and does not say that a change was
/// made when a profile switch dropped it.
void main() {
  var boxTag = 0;

  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> trackedDayBox;
  late Box<UserActivityDBO> activityBox;
  late _FailingDays days;
  late DateTime today;

  setUpAll(registerHiveAdaptersOnce);

  tearDown(() async => locator.reset());

  Future<Box<T>> openBox<T>(String name) =>
      Hive.openBox<T>('home_changes_${name}_${boxTag++}', bytes: Uint8List(0));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Home lists Toast and Egg, 100 and 200 kcal, and a ride of 150 kcal. The
  /// day's row holds 500 kcal against a goal of 2000.
  Future<void> openHome(WidgetTester tester) async {
    intakeBox = await openBox<IntakeDBO>('intake');
    trackedDayBox = await openBox<TrackedDayDBO>('day');
    activityBox = await openBox<UserActivityDBO>('activity');
    final db = FakeHiveDBProvider(
      configBox: await openBox<ConfigDBO>('config'),
      intakeBox: intakeBox,
      trackedDayBox: trackedDayBox,
      userActivityBox: activityBox,
    );
    final configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();
    final config = ConfigRepository(configDataSource);
    await AddConfigUsecase(config).setConfigDisclaimer(true);
    days = _FailingDays(db);
    final now = DateTime.now();
    today = DateTime(now.year, now.month, now.day);

    final intakes = IntakeRepository(IntakeDataSource(db));
    final activities = UserActivityRepository(UserActivityDataSource(db));
    final trackedDays = TrackedDayRepository(days);
    await intakes.addIntake(_entry('Toast', 100, today));
    await intakes.addIntake(_entry('Egg', 200, today));
    await activities.addUserActivity(
      UserActivityEntity(
        'ride',
        30,
        150,
        today,
        PhysicalActivityFixtures.moderateBicycling,
      ),
    );
    await trackedDayBox.put(
      today.toParsedDay(),
      TrackedDayDBO(
        day: today,
        calorieGoal: 2000,
        caloriesTracked: 500,
        carbsGoal: 250,
        carbsTracked: 50,
        fatGoal: 70,
        fatTracked: 50,
        proteinGoal: 100,
        proteinTracked: 50,
      ),
    );

    locator
      ..registerSingleton<HomeBloc>(
        HomeBloc(
          GetConfigUsecase(config),
          AddConfigUsecase(config),
          GetIntakeUsecase(
            intakes,
            RecipeRepository(RecipeDataSource(db)),
            HiddenRecentDataSource(db),
          ),
          DeleteIntakeUsecase(intakes),
          UpdateIntakeUsecase(intakes),
          GetUserActivityUsecase(activities),
          DeleteUserActivityUsecase(activities, config),
          AddTrackedDayUsecase(trackedDays),
          _KcalGoal(),
          _MacroGoal(),
          _FakeUpdateActivity(),
          _User(),
          _NoWater(),
          _FakeAddWater(),
          _FakeDeleteWater(),
          calorieWidgetStore: _NoWidget(),
          deleteIntakes: DeleteIntakesUsecase(intakes, trackedDays),
        ),
      )
      ..registerSingleton<ImportWorkoutsUsecase>(_FakeImportWorkouts())
      ..registerSingleton<ExportWeightsToHealthUsecase>(NoWeightExport())
      ..registerSingleton<KeptBarcodeRepository>(FakeKeptBarcodeRepository())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerSingleton<DiaryBloc>(_FakeDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerFactory<FastingBloc>(_NoFast.new);

    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: HomePage()),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Toast'), findsOneWidget);
  }

  Future<void> openDeleteDialog(WidgetTester tester) async {
    await tester.tap(find.bySemanticsIdentifier('intake-section-menu').first);
    await settle(tester);
    await tester.tap(find.text(l10nEn.deleteAllLabel));
    await settle(tester);
  }

  Future<void> dragToBin(WidgetTester tester, Finder entry) async {
    final drag = await tester.startGesture(tester.getCenter(entry));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await drag.moveTo(tester.getCenter(find.byIcon(Icons.delete_rounded)));
    await tester.pump(const Duration(milliseconds: 100));
    await drag.up();
    await settle(tester);
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await settle(tester);
  }

  /// Confirms the open dialog while a switch is queued ahead of the write.
  Future<void> confirmBehindSwitch(WidgetTester tester) async {
    final release = Completer<void>();
    // The lock is global: held on, it would hang the tests after this one.
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    final held = withTrackedDayLock(() => release.future);
    final switched = withProfileSwitchLock(() async {});
    await confirm(tester);
    release.complete();
    await settle(tester);
    await held;
    await switched;
  }

  List<double?> totals() {
    final row = trackedDayBox.get(today.toParsedDay())!;
    return [
      row.caloriesTracked,
      row.carbsTracked,
      row.fatTracked,
      row.proteinTracked,
    ];
  }

  void expectNothingChanged() {
    expect(intakeBox.values.map((dbo) => (dbo.meal.name, dbo.amount)), [
      ('Toast', 100),
      ('Egg', 100),
    ]);
    expect(activityBox.values.single.duration, 30);
    expect(totals(), [500, 50, 50, 50]);
    expect(trackedDayBox.get(today.toParsedDay())!.calorieGoal, 2000);
  }

  testWidgets('"Delete all" deletes the section with its totals', (
    tester,
  ) async {
    await openHome(tester);
    await openDeleteDialog(tester);
    await confirm(tester);

    expect(intakeBox.values, isEmpty);
    expect(totals(), [200, 20, 20, 20]);
    expect(find.text('Toast'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('"Delete all" that fails deletes nothing and says so', (
    tester,
  ) async {
    await openHome(tester);
    await openDeleteDialog(tester);
    days.failNext = true;
    await confirm(tester);

    expectNothingChanged();
    expect(find.text(l10nEn.infoEntryNotChangedLabel), findsOneWidget);
  });

  group(
    'a profile switch the write waited behind drops it, and it says so:',
    () {
      tearDown(expectNothingChanged);

      final message = find.text(l10nEn.infoEntryProfileChangedLabel);

      testWidgets('deleting a section', (tester) async {
        await openHome(tester);
        await openDeleteDialog(tester);
        await confirmBehindSwitch(tester);
        expect(message, findsOneWidget);
      });

      testWidgets('editing a food', (tester) async {
        await openHome(tester);
        await tester.tap(find.text('Toast'));
        await settle(tester);
        await tester.enterText(find.byType(TextFormField), '50');
        await confirmBehindSwitch(tester);
        expect(message, findsOneWidget);
      });

      testWidgets('dragging a food to the bin', (tester) async {
        await openHome(tester);
        await dragToBin(tester, find.text('Toast'));
        await confirmBehindSwitch(tester);
        expect(message, findsOneWidget);
      });

      testWidgets('editing an activity', (tester) async {
        await openHome(tester);
        await tester.tap(find.byType(ActivityCard));
        await settle(tester);
        await tester.enterText(find.byType(TextFormField), '60');
        await confirmBehindSwitch(tester);
        expect(message, findsOneWidget);
      });

      testWidgets('dragging an activity to the bin', (tester) async {
        await openHome(tester);
        await dragToBin(tester, find.byType(ActivityCard));
        await confirmBehindSwitch(tester);
        expect(message, findsOneWidget);
      });
    },
  );
}
