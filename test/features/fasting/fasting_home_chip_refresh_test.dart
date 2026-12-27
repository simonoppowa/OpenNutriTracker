import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/features/fasting/data/repository/fasting_repository.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_session_entity.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/acknowledge_fasting_warning_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/cancel_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/complete_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/get_active_fasting_session_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/start_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/fasting_screen.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/test_l10n.dart';

class _FakeFastingRepository extends Fake implements FastingRepository {
  final sessions = <String, FastingSessionEntity>{};

  @override
  Future<void> addSession(FastingSessionEntity session) async =>
      sessions[session.id] = session;

  @override
  Future<void> updateSession(FastingSessionEntity session) async =>
      sessions[session.id] = session;

  @override
  Future<FastingSessionEntity?> getActiveSession() async =>
      sessions.values.where((s) => s.isActive).firstOrNull;
}

class _FakeConfigRepository extends Fake implements ConfigRepository {
  @override
  Future<ConfigEntity> getConfig() async => const ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    fastingWarningAcknowledged: true,
  );
}

/// Reloads the way the real one does: loading, then loaded. With
/// [spinnerShows] a frame passes in between, so Home drops its content and
/// builds the chip anew; without it the same chip stays on screen.
class _FakeHomeBloc extends Fake implements HomeBloc {
  final _states = StreamController<HomeState>.broadcast();
  bool spinnerShows = false;
  int loads = 0;

  @override
  HomeState state = _loaded;

  @override
  Stream<HomeState> get stream => _states.stream;

  @override
  void add(HomeEvent event) => unawaited(_reload());

  Future<void> _reload() async {
    loads++;
    _states.add(state = HomeLoadingState());
    if (spinnerShows) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    _states.add(state = _loaded);
  }
}

class _NoWeightExport extends Fake implements ExportWeightsToHealthUsecase {
  @override
  Future<void> writePending() async {}
}

class _FakeImportWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  Future<int> importIfDue() async => 0;
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeNotificationService extends Fake implements NotificationService {
  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<void> cancelFastingComplete() async {}
}

final _loaded = HomeLoadedState(
  showDisclaimerDialog: false,
  totalKcalDaily: 2000,
  totalKcalLeft: 1500,
  totalKcalSupplied: 500,
  totalKcalBurned: 0,
  totalCarbsIntake: 0,
  totalFatsIntake: 0,
  totalProteinsIntake: 0,
  totalCarbsGoal: 250,
  totalFatsGoal: 70,
  totalProteinsGoal: 90,
  userActivityList: const [],
  breakfastIntakeList: const [],
  lunchIntakeList: const [],
  dinnerIntakeList: const [],
  snackIntakeList: const [],
  usesImperialUnits: false,
  bodyWeightUnit: BodyWeightUnit.kg,
  userWeightKg: 80,
  breakfastKcalTarget: 500,
  lunchKcalTarget: 500,
  dinnerKcalTarget: 500,
  snackKcalTarget: 500,
  breakfastSharePct: 25,
  lunchSharePct: 25,
  dinnerSharePct: 25,
  snackSharePct: 25,
  userGender: UserGenderEntity.male,
  userCaloriesProfile: null,
  waterMlToday: 0,
  waterGoalMl: 1900,
  waterIntakes: const [],
);

final _chip = find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.identifier == 'home-fasting-chip',
  skipOffstage: false,
);

/// #1636: Home's fasting chip has its own [FastingBloc], so it only learns
/// what happened on the fasting screen when Home reloads.
void main() {
  late _FakeFastingRepository fasts;
  late _FakeHomeBloc homeBloc;
  var sawSpinner = false;

  tearDown(() async => locator.reset());

  FastingSessionEntity fast({Duration ago = const Duration(hours: 1)}) =>
      FastingSessionEntity(
        id: 'fast',
        startedAt: DateTime.now().subtract(ago),
        targetDurationMinutes: 16 * 60,
      );

  Future<void> pumpHome(
    WidgetTester tester, {
    required bool spinnerShows,
    FastingSessionEntity? active,
  }) async {
    fasts = _FakeFastingRepository();
    if (active != null) await fasts.addSession(active);
    homeBloc = _FakeHomeBloc()..spinnerShows = spinnerShows;
    sawSpinner = false;
    final config = _FakeConfigRepository();
    locator
      ..registerSingleton<HomeBloc>(homeBloc)
      ..registerSingleton<ImportWorkoutsUsecase>(_FakeImportWorkouts())
      ..registerSingleton<ExportWeightsToHealthUsecase>(_NoWeightExport())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerSingleton<NotificationService>(_FakeNotificationService())
      ..registerFactory<FastingBloc>(
        () => FastingBloc(
          GetConfigUsecase(config),
          GetActiveFastingSessionUseCase(fasts),
          StartFastingUseCase(fasts),
          CancelFastingUseCase(fasts),
          CompleteFastingUseCase(fasts),
          AcknowledgeFastingWarningUseCase(config),
        ),
      );
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: HomePage()),
          routes: {
            NavigationOptions.fastingRoute: (_) => const FastingScreen(),
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  // Not pumpAndSettle: a running fast ticks once a second, for ever.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      sawSpinner |=
          homeBloc.state is HomeLoadingState &&
          find
              .descendant(
                of: find.byType(HomePage, skipOffstage: false),
                matching: find.byType(
                  CircularProgressIndicator,
                  skipOffstage: false,
                ),
                skipOffstage: false,
              )
              .evaluate()
              .isNotEmpty;
    }
  }

  Future<void> openFasting(WidgetTester tester) async {
    unawaited(
      Navigator.of(
        tester.element(find.byType(HomePage)),
      ).pushNamed(NavigationOptions.fastingRoute),
    );
    await settle(tester);
    expect(find.byType(FastingScreen), findsOneWidget);
  }

  Future<void> endFast(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.stop_circle_outlined));
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(l10nEn.fastingCancel),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    expect(homeBloc.loads, greaterThan(0));
    expect(sawSpinner, homeBloc.spinnerShows);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  for (final spinnerShows in [false, true]) {
    group(spinnerShows ? 'Home shows its spinner' : 'Home reloads at once', () {
      for (final (name, leave) in [
        ('system back', (WidgetTester t) => t.binding.handlePopRoute()),
        ('the back arrow', (WidgetTester t) => t.tap(find.byType(BackButton))),
      ]) {
        testWidgets('a fast ended there is gone after $name', (tester) async {
          await pumpHome(tester, spinnerShows: spinnerShows, active: fast());
          expect(_chip, findsOneWidget);

          await openFasting(tester);
          await endFast(tester);
          await leave(tester);
          await settle(tester);

          expect(find.byType(FastingScreen), findsNothing);
          expect(_chip, findsNothing);
          await unmount(tester);
        });
      }

      testWidgets('a fast started there shows', (tester) async {
        await pumpHome(tester, spinnerShows: spinnerShows);
        expect(_chip, findsNothing);

        await openFasting(tester);
        await tester.tap(find.byIcon(Icons.play_arrow_rounded));
        await settle(tester);
        await tester.binding.handlePopRoute();
        await settle(tester);

        expect(_chip, findsOneWidget);
        await unmount(tester);
      });

      testWidgets('a fast still running keeps its chip', (tester) async {
        await pumpHome(tester, spinnerShows: spinnerShows, active: fast());

        await openFasting(tester);
        await tester.binding.handlePopRoute();
        await settle(tester);

        expect(_chip, findsOneWidget);
        await unmount(tester);
      });

      testWidgets('another profile shows its own fast', (tester) async {
        await pumpHome(tester, spinnerShows: spinnerShows, active: fast());

        // What a profile switch does: other boxes, then a Home reload.
        fasts.sessions.clear();
        homeBloc.add(const LoadItemsEvent());
        await settle(tester);

        expect(_chip, findsNothing);
        await unmount(tester);
      });
    });
  }
}
