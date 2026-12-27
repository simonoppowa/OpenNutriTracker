import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';
import 'package:opennutritracker/core/data/repository/health_import_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/workout_import_report.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_sync_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../fixture/user_entity_fixtures.dart';
import '../../../../helpers/test_l10n.dart';

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  @override
  Future<void> setHealthImportEnabled(bool enabled) async {}

  @override
  Future<void> setHealthWorkoutKcalMultiplier(double multiplier) async {}
}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {
  bool healthImportEnabled = true;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    healthImportEnabled: healthImportEnabled,
  );
}

class _FakeHealthImportRepository extends Fake
    implements HealthImportRepository {
  Object? requestError;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> requestPermissions() async {
    final error = requestError;
    if (error != null) throw error;
    return true;
  }

  @override
  Future<double?> getLatestBodyFatPercent() async => null;
}

class _FakeImportWorkoutsUsecase extends Fake implements ImportWorkoutsUsecase {
  late WorkoutImportReport report;
  Object? error;

  /// Holds the import open.
  Completer<void>? gate;

  @override
  Future<WorkoutImportReport> syncNow() async {
    await gate?.future;
    final error = this.error;
    if (error != null) throw error;
    return report;
  }
}

/// The weight export has its own test file.
class _NoWeightExport extends Fake implements ExportWeightsToHealthUsecase {
  @override
  Future<HealthWeightExportStatus> getStatus() async =>
      (isAvailable: true, isEnabled: false, isPermitted: true, pendingCount: 0);
}

class _FakeGetUserUsecase extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  int reloads = 0;

  @override
  void add(HomeEvent event) => reloads++;
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

Finder _byIdentifier(String identifier) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.identifier == identifier,
);

void main() {
  const platform = 'Health Connect';
  final from = DateTime(2026, 4, 23, 12);
  const since = 'Apr 23, 2026';

  late _FakeGetConfigUsecase getConfigUsecase;
  late _FakeHealthImportRepository healthImportRepository;
  late _FakeImportWorkoutsUsecase importWorkoutsUsecase;
  late _FakeHomeBloc homeBloc;

  setUpAll(initializeDateFormatting);

  setUp(() {
    getConfigUsecase = _FakeGetConfigUsecase();
    healthImportRepository = _FakeHealthImportRepository();
    importWorkoutsUsecase = _FakeImportWorkoutsUsecase();
    homeBloc = _FakeHomeBloc();
    locator.registerSingleton<SettingsBloc>(_FakeSettingsBloc());
    locator.registerSingleton<GetConfigUsecase>(getConfigUsecase);
    locator.registerSingleton<HealthImportRepository>(healthImportRepository);
    locator.registerSingleton<ImportWorkoutsUsecase>(importWorkoutsUsecase);
    locator.registerSingleton<GetUserUsecase>(_FakeGetUserUsecase());
    locator.registerSingleton<ExportWeightsToHealthUsecase>(_NoWeightExport());
    locator.registerSingleton<HomeBloc>(homeBloc);
    locator.registerSingleton<DiaryBloc>(_FakeDiaryBloc());
    locator.registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc());
  });

  tearDown(() async => await GetIt.instance.reset());

  Future<void> pumpScreen(
    WidgetTester tester, {
    Size size = const Size(400, 1200),
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.supportedLocales,
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: const HealthSyncScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapImportNow(WidgetTester tester) async {
    await tester.tap(_byIdentifier('health-sync-import-now'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  /// The report's lines, top to bottom.
  List<String?> reportLines(WidgetTester tester) => tester
      .widgetList<Text>(
        find.descendant(
          of: _byIdentifier('health-sync-report'),
          matching: find.byType(Text),
        ),
      )
      .map((text) => text.data)
      .toList();

  Finder inSnackBar(String text) =>
      find.descendant(of: find.byType(SnackBar), matching: find.text(text));

  testWidgets('no report before anything was imported', (tester) async {
    await pumpScreen(tester);

    expect(_byIdentifier('health-sync-report'), findsNothing);
  });

  testWidgets('every workout left out is listed with its reason', (
    tester,
  ) async {
    importWorkoutsUsecase.report = WorkoutImportReport(
      completed: true,
      from: from,
      imported: 2,
      alreadyImported: 3,
      deletedEarlier: 1,
      withoutEnergy: 4,
      withoutDuration: 1,
    );

    await pumpScreen(tester);
    await tapImportNow(tester);

    expect(reportLines(tester), [
      'Found 11 workouts in $platform since $since',
      '2 workouts imported',
      '3 workouts were already imported',
      '1 workout left out: you deleted it earlier',
      '1 workout left out: it has no duration',
      '4 workouts left out: no matching calories in $platform',
      l10nEn.healthSyncReportNoEnergyHint(platform),
    ]);
    expect(inSnackBar('2 workouts imported'), findsOneWidget);
    expect(homeBloc.reloads, 1);
  });

  testWidgets('a workout left out for its calories is not "no new workouts"', (
    tester,
  ) async {
    importWorkoutsUsecase.report = WorkoutImportReport(
      completed: true,
      from: from,
      withoutEnergy: 1,
    );

    await pumpScreen(tester);
    await tapImportNow(tester);

    expect(inSnackBar(l10nEn.healthSyncNoneImportedLabel), findsOneWidget);
    expect(reportLines(tester), [
      'Found 1 workout in $platform since $since',
      l10nEn.healthSyncNoneImportedLabel,
      '1 workout left out: no matching calories in $platform',
      l10nEn.healthSyncReportNoEnergyHint(platform),
    ]);
    expect(homeBloc.reloads, 0);
  });

  testWidgets('with nothing left to import, message and report agree', (
    tester,
  ) async {
    importWorkoutsUsecase.report = WorkoutImportReport(
      completed: true,
      from: from,
      alreadyImported: 3,
      deletedEarlier: 1,
    );

    await pumpScreen(tester);
    await tapImportNow(tester);

    expect(inSnackBar('No new workouts'), findsOneWidget);
    expect(reportLines(tester), [
      'Found 4 workouts in $platform since $since',
      'No new workouts',
      '3 workouts were already imported',
      '1 workout left out: you deleted it earlier',
    ]);
  });

  testWidgets('the diary reloads when the screen was left mid-import', (
    tester,
  ) async {
    importWorkoutsUsecase
      ..gate = Completer<void>()
      ..report = WorkoutImportReport(completed: true, from: from, imported: 1);

    await pumpScreen(tester);
    await tapImportNow(tester);
    await tester.pumpWidget(const SizedBox());
    importWorkoutsUsecase.gate!.complete();
    await tester.pumpAndSettle();

    expect(homeBloc.reloads, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty health store says so and what to check', (
    tester,
  ) async {
    importWorkoutsUsecase.report = WorkoutImportReport(
      completed: true,
      from: from,
    );

    await pumpScreen(tester);
    await tapImportNow(tester);

    expect(reportLines(tester), [
      l10nEn.healthSyncReportNothingFoundLabel(platform, since),
    ]);
  });

  testWidgets('opting in shows the report without a message', (tester) async {
    getConfigUsecase.healthImportEnabled = false;
    importWorkoutsUsecase.report = WorkoutImportReport(
      completed: true,
      from: from,
    );

    await pumpScreen(tester);
    await tester.tap(_byIdentifier('health-sync-auto-import'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.healthSyncDisclosureContinueAction));
    await tester.pumpAndSettle();

    expect(_byIdentifier('health-sync-report'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    // Switching import off takes the report with it.
    await tester.tap(_byIdentifier('health-sync-auto-import'));
    await tester.pumpAndSettle();
    expect(_byIdentifier('health-sync-report'), findsNothing);
  });

  testWidgets('a run that was cut short is reported as unfinished', (
    tester,
  ) async {
    importWorkoutsUsecase.report = const WorkoutImportReport(
      completed: false,
      imported: 1,
    );

    await pumpScreen(tester);
    await tapImportNow(tester);

    expect(inSnackBar(l10nEn.healthSyncFailedLabel(platform)), findsOneWidget);
    expect(_byIdentifier('health-sync-report'), findsNothing);
    // What it did file still has to show up in the diary.
    expect(homeBloc.reloads, 1);
  });

  for (final (name, error) in [
    ('a missing grant', HealthAccessDeniedError('missing')),
    ('a revoked grant', PlatformException(code: 'permission_denied')),
  ]) {
    testWidgets('$name asks for the access', (tester) async {
      importWorkoutsUsecase.error = error;

      await pumpScreen(tester);
      await tapImportNow(tester);

      expect(
        inSnackBar(l10nEn.healthSyncPermissionDeniedLabel(platform)),
        findsOneWidget,
      );
    });
  }

  testWidgets('any other failure does not blame the access, and clears the '
      'report of the run before it', (tester) async {
    importWorkoutsUsecase.report = WorkoutImportReport(
      completed: true,
      from: from,
    );
    await pumpScreen(tester);
    await tapImportNow(tester);
    expect(_byIdentifier('health-sync-report'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));

    importWorkoutsUsecase.error = PlatformException(
      code: 'health_connect_unavailable',
    );
    await tapImportNow(tester);

    expect(inSnackBar(l10nEn.healthSyncFailedLabel(platform)), findsOneWidget);
    expect(
      find.text(l10nEn.healthSyncPermissionDeniedLabel(platform)),
      findsNothing,
    );
    expect(_byIdentifier('health-sync-report'), findsNothing);
  });

  testWidgets('a health store that fails while opting in is not called a '
      'refusal', (tester) async {
    getConfigUsecase.healthImportEnabled = false;
    healthImportRepository.requestError = PlatformException(
      code: 'health_connect_unavailable',
    );

    await pumpScreen(tester);
    await tester.tap(_byIdentifier('health-sync-auto-import'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.healthSyncDisclosureContinueAction));
    await tester.pumpAndSettle();

    expect(inSnackBar(l10nEn.healthSyncFailedLabel(platform)), findsOneWidget);
    expect(
      tester
          .widget<SwitchListTile>(
            find.descendant(
              of: _byIdentifier('health-sync-auto-import'),
              matching: find.byType(SwitchListTile),
            ),
          )
          .value,
      isFalse,
    );
  });

  testWidgets('the report wraps on a small screen with large text', (
    tester,
  ) async {
    importWorkoutsUsecase.report = WorkoutImportReport(
      completed: true,
      from: from,
      imported: 1,
      deletedEarlier: 12,
      withoutEnergy: 12,
    );

    await pumpScreen(tester, size: const Size(320, 2400), textScale: 2);
    await tapImportNow(tester);

    expect(reportLines(tester), hasLength(5));
    expect(tester.takeException(), isNull);
  });
}
