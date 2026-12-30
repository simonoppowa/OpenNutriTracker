import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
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

import '../../helpers/fake_kept_barcodes.dart';
import '../../helpers/test_l10n.dart';

class _FakeFastingRepository extends Fake implements FastingRepository {
  final sessions = <String, FastingSessionEntity>{};
  bool failWrites = false;

  @override
  Future<void> addSession(FastingSessionEntity session) async =>
      sessions[session.id] = session;

  @override
  Future<void> updateSession(FastingSessionEntity session) async {
    if (failWrites) throw StateError('disk full');
    sessions[session.id] = session;
  }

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
  DateTime currentDay = DateTime(2026, 6, 15);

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
  Future<bool> areNotificationsBlocked() async => false;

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
  // Every bloc handed out, the chip's first.
  final blocs = <FastingBloc>[];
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
    _FakeFastingRepository? stored,
  }) async {
    fasts = stored ?? _FakeFastingRepository();
    blocs.clear();
    if (active != null) await fasts.addSession(active);
    homeBloc = _FakeHomeBloc()..spinnerShows = spinnerShows;
    sawSpinner = false;
    final config = _FakeConfigRepository();
    locator
      ..registerSingleton<HomeBloc>(homeBloc)
      ..registerSingleton<KeptBarcodeRepository>(FakeKeptBarcodeRepository())
      ..registerSingleton<ImportWorkoutsUsecase>(_FakeImportWorkouts())
      ..registerSingleton<ExportWeightsToHealthUsecase>(_NoWeightExport())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerSingleton<NotificationService>(_FakeNotificationService())
      ..registerFactory<FastingBloc>(() {
        final bloc = FastingBloc(
          GetConfigUsecase(config),
          GetActiveFastingSessionUseCase(fasts),
          StartFastingUseCase(fasts),
          CancelFastingUseCase(fasts),
          CompleteFastingUseCase(fasts),
          AcknowledgeFastingWarningUseCase(config),
        );
        blocs.add(bloc);
        return bloc;
      });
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

  group('a finished fast', () {
    final chipDone = find.descendant(
      of: _chip,
      matching: find.text(l10nEn.fastingNotificationCompleteTitle),
      skipOffstage: false,
    );
    final screenDone = find.text(l10nEn.fastingComplete);
    final startButton = find.byIcon(Icons.play_arrow_rounded);

    FastingSessionEntity overdue() => fast(ago: const Duration(hours: 20));

    DateTime targetOf(FastingSessionEntity session) =>
        session.startedAt.add(const Duration(hours: 16));

    /// Lets the target pass for every open bloc, as their own timers would.
    Future<void> reachTarget(WidgetTester tester) async {
      final later = DateTime.now().add(const Duration(hours: 17));
      for (final bloc in blocs.where((b) => !b.isClosed)) {
        bloc.add(FastingTicked(later));
      }
      await tester.pump();
      await tester.pump();
    }

    Future<void> tapChip(WidgetTester tester) async {
      await tester.tap(_chip);
      await settle(tester);
      expect(find.byType(FastingScreen), findsOneWidget);
    }

    Future<void> close(WidgetTester tester) async {
      await tester.tap(find.text(l10nEn.dialogCloseLabel));
      await settle(tester);
      expect(find.byType(FastingScreen), findsNothing);
    }

    Future<void> restart(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await locator.reset();
      await pumpHome(tester, spinnerShows: false, stored: fasts);
      await settle(tester);
    }

    testWidgets('is still there when the app opens long after the target', (
      tester,
    ) async {
      final session = overdue();
      await pumpHome(tester, spinnerShows: false, active: session);
      await settle(tester);
      expect(chipDone, findsOneWidget);

      await tapChip(tester);
      expect(screenDone, findsOneWidget);
      expect(fasts.sessions['fast']!.completedAt, targetOf(session));
      expect(fasts.sessions['fast']!.cancelledAt, isNull);

      await close(tester);
      expect(_chip, findsNothing);

      await openFasting(tester);
      expect(screenDone, findsNothing);
      expect(startButton, findsOneWidget);
      await unmount(tester);
    });

    testWidgets('shows on Home when the target passes there', (tester) async {
      await pumpHome(tester, spinnerShows: false, active: fast());
      expect(chipDone, findsNothing);

      await reachTarget(tester);
      await settle(tester);

      expect(chipDone, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('is stored once, with its target, when both are open', (
      tester,
    ) async {
      final session = fast();
      await pumpHome(tester, spinnerShows: false, active: session);
      await openFasting(tester);

      await reachTarget(tester);
      expect(screenDone, findsOneWidget);
      expect(fasts.sessions['fast']!.completedAt, targetOf(session));

      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(_chip, findsNothing);
      await unmount(tester);
    });

    testWidgets('survives a restart until it was seen', (tester) async {
      await pumpHome(tester, spinnerShows: false, active: overdue());
      await settle(tester);

      await restart(tester);
      expect(chipDone, findsOneWidget);

      await tapChip(tester);
      expect(screenDone, findsOneWidget);

      await restart(tester);
      expect(_chip, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('waits in its own profile', (tester) async {
      final finished = overdue();
      await pumpHome(tester, spinnerShows: false, active: finished);
      await settle(tester);
      expect(chipDone, findsOneWidget);

      final running = FastingSessionEntity(
        id: 'other',
        startedAt: DateTime.now().subtract(const Duration(hours: 1)),
        targetDurationMinutes: 16 * 60,
      );
      fasts.sessions
        ..clear()
        ..['other'] = running;
      homeBloc.add(const LoadItemsEvent());
      await settle(tester);
      expect(_chip, findsOneWidget);
      expect(chipDone, findsNothing);
      expect(fasts.sessions, {'other': running});

      fasts.sessions
        ..clear()
        ..['fast'] = finished;
      homeBloc.add(const LoadItemsEvent());
      await settle(tester);
      expect(chipDone, findsOneWidget);
      await unmount(tester);
    });

    testWidgets('is not written into a profile just switched to', (
      tester,
    ) async {
      await pumpHome(tester, spinnerShows: false, active: fast());

      // The boxes have changed, Home has not reloaded yet.
      fasts.sessions.clear();
      await reachTarget(tester);

      expect(fasts.sessions, isEmpty);
      homeBloc.add(const LoadItemsEvent());
      await settle(tester);
      expect(_chip, findsNothing);
      await unmount(tester);
    });

    testWidgets('stays on Home when storing it fails, and is tried again', (
      tester,
    ) async {
      final session = overdue();
      await pumpHome(tester, spinnerShows: false, active: session);
      await settle(tester);

      fasts.failWrites = true;
      await tapChip(tester);
      expect(screenDone, findsOneWidget);
      await close(tester);
      expect(chipDone, findsOneWidget);

      fasts.failWrites = false;
      await tapChip(tester);
      expect(screenDone, findsOneWidget);
      expect(fasts.sessions['fast']!.completedAt, targetOf(session));
      await close(tester);
      expect(_chip, findsNothing);
      await unmount(tester);
    });

    testWidgets('runs on when the clock is set back before it was seen', (
      tester,
    ) async {
      await pumpHome(tester, spinnerShows: false, active: fast());
      await reachTarget(tester);
      expect(chipDone, findsOneWidget);

      // Back at the real time, 15 hours before the target.
      homeBloc.add(const LoadItemsEvent());
      await settle(tester);

      expect(_chip, findsOneWidget);
      expect(chipDone, findsNothing);
      expect(fasts.sessions['fast']!.isActive, isTrue);
      await unmount(tester);
    });

    testWidgets('one ended by hand is not turned into a finished one', (
      tester,
    ) async {
      await pumpHome(tester, spinnerShows: false, active: fast());
      await openFasting(tester);
      await endFast(tester);
      final ended = fasts.sessions['fast']!;
      expect(ended.cancelledAt, isNotNull);

      // The chip behind the screen still counts and passes the target.
      await reachTarget(tester);
      expect(fasts.sessions['fast'], ended);

      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(_chip, findsNothing);
      await unmount(tester);
    });

    testWidgets('fits a small screen with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final session = overdue();
      final overflows = <String>[];
      final onError = FlutterError.onError;
      FlutterError.onError = (details) =>
          overflows.add(details.toString(minLevel: DiagnosticLevel.info));
      await pumpHome(tester, spinnerShows: false, active: session);
      await settle(tester);
      FlutterError.onError = onError;

      // Other parts of Home have overflows of their own at this size.
      expect(
        overflows.where((e) => e.contains('fasting_home_chip.dart')),
        isEmpty,
      );
      expect(chipDone, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
