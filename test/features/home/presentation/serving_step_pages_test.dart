import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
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
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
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
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/step_intake_serving_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_card.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_sort_type.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../fixture/user_entity_fixtures.dart';
import '../../../helpers/fake_hive_db_provider.dart';
import '../../../helpers/fake_kept_barcodes.dart';
import '../../../helpers/hive_test_setup.dart';
import '../../../helpers/no_weight_export.dart';
import '../../../helpers/test_l10n.dart';

/// − and + on a logged food (#1300), tapped on the real Home and Diary pages
/// with their real blocs and in-memory boxes.
class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

class _FakeUpdateActivity extends Fake implements UpdateUserActivityUsecase {}

class _FakeAddWater extends Fake implements AddWaterIntakeUsecase {}

class _FakeDeleteWater extends Fake implements DeleteWaterIntakeUsecase {}

class _NoImport extends Fake implements ImportWorkoutsUsecase {
  @override
  Future<int> importIfDue() async => 0;
}

class _TrendsBloc extends Fake implements TrendsBloc {
  int refreshes = 0;

  @override
  void add(TrendsEvent event) {
    if (event is RefreshTrendsEvent) refreshes++;
  }
}

class _NoFasting extends Fake implements FastingBloc {
  @override
  FastingState get state => const FastingInitial();

  @override
  Stream<FastingState> get stream => const Stream.empty();

  @override
  void add(FastingEvent event) {}

  @override
  Future<void> close() async {}
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getTodayEntries({
    required int dayStartOffsetTotalMinutes,
  }) async => [];
}

class _User extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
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

class _NoWidget extends Fake implements CalorieWidgetStore {
  @override
  int generation = 0;

  @override
  Future<void> write(
    CalorieWidgetSnapshot snapshot,
    CalorieWidgetLabels labels, {
    int? generation,
  }) async {}

  @override
  Future<void> clear() async {}

  @override
  Future<void> relabel(S s) async {}
}

/// 200 kcal per 100 g, in servings of 10 g: 20 kcal each.
IntakeEntity _food(String name, double amount) => IntakeEntity(
  id: name,
  unit: 'serving',
  amount: amount,
  type: IntakeTypeEntity.breakfast,
  dateTime: DateTime.now(),
  meal: MealEntity(
    code: name,
    name: name,
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: 10,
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
    source: MealSourceEntity.off,
  ),
);

void main() {
  final locator = GetIt.instance;
  var tag = 0;
  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> dayBox;
  late _TrendsBloc trends;

  setUpAll(registerHiveAdaptersOnce);
  tearDown(locator.reset);

  Future<void> pumpPage(
    WidgetTester tester,
    Widget page, {
    DiarySortType? sort,
  }) async {
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('pages_${name}_$tag', bytes: Uint8List(0));
    tag++;
    intakeBox = await open<IntakeDBO>('intake');
    dayBox = await open<TrackedDayDBO>('day');
    final db = FakeHiveDBProvider(
      configBox: await open<ConfigDBO>('config'),
      intakeBox: intakeBox,
      trackedDayBox: dayBox,
      userActivityBox: await open<UserActivityDBO>('activity'),
    );
    final configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();
    await configDataSource.setConfigDisclaimer(true);
    if (sort != null) {
      await configDataSource.setDiarySortPreference('breakfast', sort.index);
    }
    final configs = ConfigRepository(configDataSource);
    final intakes = IntakeRepository(IntakeDataSource(db));
    final days = TrackedDayRepository(TrackedDayDataSource(db));
    final activities = UserActivityRepository(UserActivityDataSource(db));
    // 60 and 40 kcal.
    await intakes.addIntake(_food('Bread', 30));
    await intakes.addIntake(_food('Cheese', 20));
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await dayBox.put(
      today.toParsedDay(),
      TrackedDayDBO(
        day: today,
        calorieGoal: 2000,
        caloriesTracked: 100,
        carbsGoal: 250,
        carbsTracked: 20,
        fatGoal: 70,
        fatTracked: 1,
        proteinGoal: 100,
        proteinTracked: 3,
      ),
    );

    final getConfig = GetConfigUsecase(configs);
    final addConfig = AddConfigUsecase(configs);
    final getDay = GetTrackedDayUsecase(days);
    final getIntake = GetIntakeUsecase(
      intakes,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    locator
      ..registerSingleton<StepIntakeServingUsecase>(
        StepIntakeServingUsecase(intakes, days),
      )
      ..registerSingleton<TrendsBloc>(trends = _TrendsBloc())
      ..registerSingleton<DiaryBloc>(DiaryBloc(getDay, getConfig, getIntake))
      ..registerSingleton<CalendarDayBloc>(
        CalendarDayBloc(
          GetUserActivityUsecase(activities),
          getIntake,
          DeleteIntakeUsecase(intakes),
          DeleteUserActivityUsecase(activities, configs),
          getDay,
          AddTrackedDayUsecase(days),
          UpdateIntakeUsecase(intakes),
          _FakeUpdateActivity(),
          getConfig,
          addConfig,
        ),
      )
      ..registerSingleton<HomeBloc>(
        HomeBloc(
          getConfig,
          addConfig,
          getIntake,
          DeleteIntakeUsecase(intakes),
          UpdateIntakeUsecase(intakes),
          GetUserActivityUsecase(activities),
          DeleteUserActivityUsecase(activities, configs),
          AddTrackedDayUsecase(days),
          _KcalGoal(),
          _MacroGoal(),
          _FakeUpdateActivity(),
          _User(),
          _NoWater(),
          _FakeAddWater(),
          _FakeDeleteWater(),
          calorieWidgetStore: _NoWidget(),
        ),
      )
      ..registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new)
      ..registerFactory<ActivityDetailBloc>(_FakeActivityDetailBloc.new)
      ..registerFactory<ImportWorkoutsUsecase>(_NoImport.new)
      ..registerSingleton<ExportWeightsToHealthUsecase>(NoWeightExport())
      ..registerSingleton<KeptBarcodeRepository>(FakeKeptBarcodeRepository())
      ..registerFactory<FastingBloc>(_NoFasting.new);

    tester.view.physicalSize = const Size(393, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          home: Scaffold(body: page),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Finder cardOf(String food) =>
      find.ancestor(of: find.text(food), matching: find.byType(IntakeCard));
  Finder button(String food, String id) => find.descendant(
    of: cardOf(food),
    matching: find.bySemanticsIdentifier('intake-serving-$id'),
  );
  double amountOf(String food) =>
      intakeBox.values.singleWhere((intake) => intake.id == food).amount;
  double kcalToday() => dayBox.values.single.caloriesTracked;

  for (final (name, page) in [
    ('Home', const HomePage()),
    ('the Diary', const DiaryPage()),
  ]) {
    testWidgets('quick taps on $name each count once', (tester) async {
      await pumpPage(tester, page);
      expect(find.text('3 servings'), findsOneWidget);

      // At one spot, a frame apart, as a finger taps: a reload that blanked
      // the page for a frame would drop a tap.
      final spot = tester.getCenter(button('Bread', 'add'));
      for (var i = 0; i < 4; i++) {
        final finger = await tester.startGesture(spot);
        await tester.pump(const Duration(milliseconds: 16));
        await finger.up();
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byType(CircularProgressIndicator), findsNothing);
      }
      // And two without a frame between them.
      await tester.tapAt(spot);
      await tester.tapAt(spot);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      expect(amountOf('Bread'), 90);
      expect(amountOf('Cheese'), 20);
      expect(kcalToday(), closeTo(220, 1e-9));
      expect(trends.refreshes, 6);
      expect(find.text('9 servings'), findsOneWidget);
      expect(find.text('90 g'), findsOneWidget);
      expect(find.textContaining('220'), findsWidgets);
      expect(find.byType(EditDialog), findsNothing);
    });

    testWidgets('− on $name stops at one serving and keeps the entry', (
      tester,
    ) async {
      await pumpPage(tester, page);
      final spot = tester.getCenter(button('Bread', 'remove'));
      for (var i = 0; i < 6; i++) {
        await tester.tapAt(spot);
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pump(const Duration(milliseconds: 50));
      expect(amountOf('Bread'), 10);
      expect(find.text('1 serving'), findsOneWidget);
      expect(kcalToday(), closeTo(60, 1e-9));
      expect(find.byType(EditDialog), findsNothing);

      await tester.tap(find.text('Bread'));
      await tester.pumpAndSettle();
      expect(find.byType(EditDialog), findsOneWidget);
    });
  }

  testWidgets('a stepped row stays under the finger when sorted by energy', (
    tester,
  ) async {
    await pumpPage(tester, const DiaryPage(), sort: DiarySortType.kcal);
    double top(String food) => tester.getTopLeft(cardOf(food)).dy;
    expect(top('Bread'), lessThan(top('Cheese')));

    // From 40 to 100 kcal, past Bread's 60.
    final spot = tester.getCenter(button('Cheese', 'add'));
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(spot);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 50));
    expect(amountOf('Cheese'), 50);
    expect(amountOf('Bread'), 30);
    expect(top('Bread'), lessThan(top('Cheese')));

    // Opening an entry ends the hold, so that an edit sorts the list.
    await tester.tap(find.text('Bread'));
    await tester.pumpAndSettle();
    expect(find.byType(EditDialog), findsOneWidget);
    expect(top('Cheese'), lessThan(top('Bread')));
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    // From 60 to 120 kcal, past Cheese's 100.
    final next = tester.getCenter(button('Bread', 'add'));
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(next);
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(amountOf('Bread'), 60);
    expect(top('Cheese'), lessThan(top('Bread')));

    // Picking the sort again puts the list in order.
    await tester.tap(find.bySemanticsIdentifier('diary-section-sort-menu'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(
        CheckedPopupMenuItem<DiarySortType>,
        l10nEn.diarySortByKcal,
      ),
    );
    await tester.pumpAndSettle();
    expect(top('Bread'), lessThan(top('Cheese')));
  });

  testWidgets('a step that cannot be saved says so', (tester) async {
    await pumpPage(tester, const HomePage());
    await locator.unregister<StepIntakeServingUsecase>();
    locator.registerSingleton<StepIntakeServingUsecase>(_FailingStep());
    await tester.tap(button('Bread', 'add'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text(l10nEn.intakeServingStepFailedLabel), findsOneWidget);
    expect(find.text('3 servings'), findsOneWidget);
  });
}

class _FailingStep extends Fake implements StepIntakeServingUsecase {
  @override
  Future<void> step(String intakeId, {required bool add}) async =>
      throw StateError('disk full');
}
