import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/dashboard_widget.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../fixture/user_entity_fixtures.dart';
import '../../../helpers/fake_kept_barcodes.dart';
import '../../../helpers/no_weight_export.dart';
import '../../../helpers/page_load_harness.dart';

// When Home could not read its data it kept its progress circle for good. The
// real bloc and page run here over sources that fail on demand.

class _NoIntakes extends Fake implements GetIntakeUsecase {
  @override
  Future<List<IntakeEntity>> getTodayBreakfastIntake({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];

  @override
  Future<List<IntakeEntity>> getTodayLunchIntake({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];

  @override
  Future<List<IntakeEntity>> getTodayDinnerIntake({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];

  @override
  Future<List<IntakeEntity>> getTodaySnackIntake({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];

  @override
  Future<List<IntakeEntity>> getTodayExtraMealIntakes({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];
}

class _NoActivities extends Fake implements GetUserActivityUsecase {
  @override
  Future<List<UserActivityEntity>> getTodayUserActivity({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];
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

/// Tells one load, or one profile, from the next on screen.
class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  double goal = 2000;

  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async => goal;
}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {
  double carbs = 250;

  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => carbs;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 70;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 90;
}

class _WidgetStore extends Fake implements CalorieWidgetStore {
  final goals = <double>[];

  @override
  int get generation => 0;

  @override
  Future<void> write(
    CalorieWidgetSnapshot snapshot,
    CalorieWidgetLabels labels, {
    int? generation,
  }) async => goals.add(snapshot.goalKcal.toDouble());

  @override
  Future<void> clear() async {}

  @override
  Future<void> relabel(S s) async {}
}

class _NoWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  Future<int> importIfDue() async => 0;
}

class _IdleFasting extends Fake implements FastingBloc {
  @override
  FastingState get state => const FastingInitial();

  @override
  Stream<FastingState> get stream => const Stream.empty();

  @override
  void add(FastingEvent event) {}

  @override
  Future<void> close() async {}
}

class _MealDetail extends Fake implements MealDetailBloc {}

class _AddConfig extends Fake implements AddConfigUsecase {}

class _DeleteIntake extends Fake implements DeleteIntakeUsecase {}

class _UpdateIntake extends Fake implements UpdateIntakeUsecase {}

class _DeleteActivity extends Fake implements DeleteUserActivityUsecase {}

class _AddTrackedDay extends Fake implements AddTrackedDayUsecase {}

class _UpdateActivity extends Fake implements UpdateUserActivityUsecase {}

class _AddWater extends Fake implements AddWaterIntakeUsecase {}

class _DeleteWater extends Fake implements DeleteWaterIntakeUsecase {}

void main() {
  const retry = 'home-retry';
  late GatedConfig config;
  late _KcalGoal kcalGoal;
  late _MacroGoal macroGoal;
  late _WidgetStore widgetStore;

  setUp(() {
    config = GatedConfig();
    kcalGoal = _KcalGoal();
    macroGoal = _MacroGoal();
    widgetStore = _WidgetStore();
    // Lazy, so it is created inside the test's fake clock.
    locator
      ..registerLazySingleton<HomeBloc>(
        () => HomeBloc(
          config,
          _AddConfig(),
          _NoIntakes(),
          _DeleteIntake(),
          _UpdateIntake(),
          _NoActivities(),
          _DeleteActivity(),
          _AddTrackedDay(),
          kcalGoal,
          macroGoal,
          _UpdateActivity(),
          _User(),
          _NoWater(),
          _AddWater(),
          _DeleteWater(),
          calorieWidgetStore: widgetStore,
        ),
      )
      ..registerSingleton<ImportWorkoutsUsecase>(_NoWorkouts())
      ..registerSingleton<ExportWeightsToHealthUsecase>(NoWeightExport())
      ..registerSingleton<KeptBarcodeRepository>(FakeKeptBarcodeRepository())
      ..registerSingleton<MealDetailBloc>(_MealDetail())
      ..registerFactory<FastingBloc>(_IdleFasting.new);
  });

  tearDown(() async => locator.reset());

  Future<void> reload(WidgetTester tester) async {
    // What every logged, changed or deleted entry sends.
    locator<HomeBloc>().add(const LoadItemsEvent());
    await settleLoad(tester);
  }

  void expectGoal(WidgetTester tester, double goal) {
    expect(find.byType(ErrorDialog), findsNothing);
    expect(loadSpinner, findsNothing);
    expect(
      tester
          .widget<DashboardWidget>(find.byType(DashboardWidget))
          .totalKcalDaily,
      goal,
    );
  }

  testWidgets('a failing first load shows the error and logs it once', (
    tester,
  ) async {
    final errors = recordErrors();
    config.fails = true;
    await pumpLoadingPage(tester, const HomePage());

    expectLoadError(retry);
    expect(errors, hasLength(1));
    expect(errors.single.error, isA<StateError>());
    expect(errors.single.stackTrace, isNotNull);
  });

  testWidgets('Retry shows progress, then Home once the data can be read', (
    tester,
  ) async {
    config
      ..fails = true
      ..gates.addAll([Completer()..complete(), Completer()]);
    await pumpLoadingPage(tester, const HomePage());

    config.fails = false;
    await tester.tap(retryButton(retry));
    await settleLoad(tester);
    expect(loadSpinner, findsOneWidget);
    expect(find.byType(ErrorDialog), findsNothing);

    config.gates.last.complete();
    await settleLoad(tester);
    expectGoal(tester, 2000);
  });

  testWidgets('a Retry that fails again shows the error again, and the next '
      'one still works', (tester) async {
    config.fails = true;
    await pumpLoadingPage(tester, const HomePage());

    await tester.tap(retryButton(retry));
    await settleLoad(tester);
    expect(config.loads, 2);
    expectLoadError(retry);

    config.fails = false;
    await tester.tap(retryButton(retry));
    await settleLoad(tester);
    expectGoal(tester, 2000);
  });

  testWidgets('a failing refresh replaces the old numbers, and the next '
      'reload brings Home back by itself', (tester) async {
    await pumpLoadingPage(tester, const HomePage());
    expectGoal(tester, 2000);

    config.fails = true;
    await reload(tester);
    expectLoadError(retry);
    expect(find.byType(DashboardWidget), findsNothing);

    config.fails = false;
    kcalGoal.goal = 1800;
    await reload(tester);
    expectGoal(tester, 1800);
  });

  for (final fails in [false, true]) {
    testWidgets('an old load that ${fails ? 'fails' : 'succeeds'} late does '
        'not replace the newer numbers', (tester) async {
      config.gates.add(Completer());
      await pumpLoadingPage(tester, const HomePage());
      expect(loadSpinner, findsOneWidget);
      await reload(tester);
      expectGoal(tester, 2000);

      config.fails = fails;
      kcalGoal.goal = 1500;
      config.gates.single.complete();
      await settleLoad(tester);
      expectGoal(tester, 2000);
      // Nor on the home screen widget.
      expect(widgetStore.goals, [2000]);
    });
  }

  testWidgets('an old load that fails while a newer one still reads shows no '
      'error', (tester) async {
    config.gates.addAll([Completer(), Completer()]);
    await pumpLoadingPage(tester, const HomePage());
    await reload(tester);

    config.fails = true;
    config.gates[0].complete();
    await settleLoad(tester);
    expect(find.byType(ErrorDialog), findsNothing);
    expect(loadSpinner, findsOneWidget);

    config.fails = false;
    config.gates[1].complete();
    await settleLoad(tester);
    expectGoal(tester, 2000);
  });

  testWidgets('an old load that succeeds late does not hide a newer error', (
    tester,
  ) async {
    config.gates.addAll([Completer(), Completer()]);
    await pumpLoadingPage(tester, const HomePage());
    await reload(tester);

    config.fails = true;
    config.gates[1].complete();
    await settleLoad(tester);
    expectLoadError(retry);

    config.fails = false;
    config.gates[0].complete();
    await settleLoad(tester);
    expectLoadError(retry);
  });

  test('an error after Home is shown is logged and leaves Home up', () async {
    final errors = recordErrors();
    // Cannot be rounded for the home screen widget, which is written last.
    macroGoal.carbs = double.infinity;
    final bloc = locator<HomeBloc>()..add(const LoadItemsEvent());
    await pumpEventQueue();
    expect(errors, hasLength(1));
    expect(bloc.state, isA<HomeLoadedState>());
    await bloc.close();
  });

  testWidgets('after a profile switch a failed load shows nothing of the '
      'previous profile', (tester) async {
    // The previous profile is still loading when the switch comes.
    config.gates.addAll([Completer()..complete(), Completer()]);
    await pumpLoadingPage(tester, const HomePage(key: ValueKey('first')));
    expectGoal(tester, 2000);
    await reload(tester);

    // The switch reloads the bloc, which stays, and replaces the main screen.
    config.fails = true;
    locator<HomeBloc>().add(const LoadItemsEvent());
    await pumpLoadingPage(tester, const HomePage(key: ValueKey('second')));
    expectLoadError(retry);

    config.fails = false;
    config.gates.last.complete();
    await settleLoad(tester);
    expectLoadError(retry);

    kcalGoal.goal = 1700;
    await tester.tap(retryButton(retry));
    await settleLoad(tester);
    expectGoal(tester, 1700);
  });

  testWidgets('at 320 px and the largest text Retry stays in reach', (
    tester,
  ) async {
    config.fails = true;
    await pumpLoadingPage(
      tester,
      const HomePage(),
      size: const Size(320, 480),
      textScale: 3.2,
    );
    config.gates.addAll([Completer(), Completer()]);
    await expectRetryReachable(tester, retry);
    await settleLoad(tester);
    expect(config.loads, 2);
  });
}
