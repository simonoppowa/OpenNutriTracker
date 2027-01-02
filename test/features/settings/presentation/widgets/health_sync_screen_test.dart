import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';
import 'package:opennutritracker/core/data/repository/health_export_repository.dart';
import 'package:opennutritracker/core/data/repository/health_import_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/workout_import_report.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/utils/calc/workout_compensation_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_disclosure_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_sync_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../fixture/user_entity_fixtures.dart';
import '../../../../helpers/test_l10n.dart';

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  final List<bool> importEnabledCalls = [];
  final List<double> multiplierCalls = [];
  final List<bool> exportEnabledCalls = [];

  @override
  Future<void> setHealthImportEnabled(bool enabled) async {
    importEnabledCalls.add(enabled);
  }

  @override
  Future<void> setHealthWorkoutKcalMultiplier(double multiplier) async {
    multiplierCalls.add(multiplier);
  }

  @override
  Future<void> setHealthExportEnabled(bool enabled) async {
    exportEnabledCalls.add(enabled);
  }
}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {
  ConfigEntity config = const ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
  );

  @override
  Future<ConfigEntity> getConfig() async => config;
}

class _FakeHealthImportRepository extends Fake
    implements HealthImportRepository {
  bool available = true;
  bool granted = true;
  double? bodyFatPercent;
  int requestPermissionsCalls = 0;
  Object? requestError;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> requestPermissions() async {
    requestPermissionsCalls++;
    final error = requestError;
    if (error != null) throw error;
    if (grantsActiveCalories) activeCaloriesMissing = false;
    return granted;
  }

  bool activeCaloriesMissing = false;
  bool grantsActiveCalories = false;
  Object? activeCaloriesError;

  @override
  Future<bool> isActiveCaloriesGrantMissing() async {
    final error = activeCaloriesError;
    if (error != null) throw error;
    return activeCaloriesMissing;
  }

  @override
  Future<double?> getLatestBodyFatPercent() async => bodyFatPercent;
}

class _FakeHealthExportRepository extends Fake
    implements HealthExportRepository {
  bool granted = true;
  int requestPermissionsCalls = 0;
  Object? checkError;

  @override
  Future<bool> requestPermissions() async {
    requestPermissionsCalls++;
    return granted;
  }

  @override
  Future<bool> hasPermissions() async {
    if (checkError case final error?) throw error;
    return granted;
  }
}

class _FakeExportDiaryToHealthUsecase extends Fake
    implements ExportDiaryToHealthUsecase {
  int exportNowCalls = 0;
  Object? error;

  /// What the switch had stored each time the recent days were put down to
  /// be written again.
  final List<List<bool>> rewrites = [];
  final _FakeSettingsBloc settingsBloc;
  Object? rewriteError;

  _FakeExportDiaryToHealthUsecase(this.settingsBloc);

  @override
  Future<void> rewriteRecentDays() async {
    rewrites.add([...settingsBloc.exportEnabledCalls]);
    if (rewriteError case final error?) throw error;
  }

  @override
  Future<int> exportNow() async {
    exportNowCalls++;
    if (error case final error?) throw error;
    return 0;
  }
}

class _FakeImportWorkoutsUsecase extends Fake implements ImportWorkoutsUsecase {
  int importedCount = 0;
  int importNowCalls = 0;
  Object? importError;
  int energyUpdates = 0;

  @override
  Future<WorkoutImportReport> syncNow() async {
    importNowCalls++;
    final error = importError;
    if (error != null) throw error;
    return WorkoutImportReport(
      completed: true,
      imported: importedCount,
      alreadyImported: energyUpdates,
      energyUpdated: energyUpdates,
    );
  }
}

class _FakeGetUserUsecase extends Fake implements GetUserUsecase {
  final UserEntity user;

  _FakeGetUserUsecase(this.user);

  @override
  Future<UserEntity> getUserData() async => user;
}

class _RecordingHomeBloc extends Fake implements HomeBloc {
  final events = <HomeEvent>[];

  @override
  void add(HomeEvent event) => events.add(event);
}

class _RecordingDiaryBloc extends Fake implements DiaryBloc {
  final events = <DiaryEvent>[];

  @override
  void add(DiaryEvent event) => events.add(event);
}

class _RecordingCalendarDayBloc extends Fake implements CalendarDayBloc {
  final events = <CalendarDayEvent>[];

  @override
  void add(CalendarDayEvent event) => events.add(event);
}

Widget _wrap(Widget child) {
  return MaterialApp(
    localizationsDelegates: const [S.delegate],
    supportedLocales: S.supportedLocales,
    home: child,
  );
}

/// Finds the widget carrying an accessibility identifier, which is how the
/// screen's interactive rows are addressed.
Finder _byIdentifier(String identifier) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.identifier == identifier,
);

final _importSwitch = find.descendant(
  of: _byIdentifier('health-sync-auto-import'),
  matching: find.byType(SwitchListTile),
);

void main() {
  late _FakeSettingsBloc settingsBloc;
  late _FakeGetConfigUsecase getConfigUsecase;
  late _FakeHealthImportRepository healthImportRepository;
  late _FakeImportWorkoutsUsecase importWorkoutsUsecase;
  late _FakeHealthExportRepository healthExportRepository;
  late _FakeExportDiaryToHealthUsecase exportUsecase;

  final user = UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;

  /// What the screen should be offering this user. Read from the calculator
  /// rather than restated, so the tests follow it if the anchors move.
  final suggestedMultiplier = WorkoutCompensationCalc.suggestedMultiplier(
    user: user,
  );
  final suggestedPercent = (suggestedMultiplier * 100).round();

  setUp(() {
    settingsBloc = _FakeSettingsBloc();
    getConfigUsecase = _FakeGetConfigUsecase();
    healthImportRepository = _FakeHealthImportRepository();
    importWorkoutsUsecase = _FakeImportWorkoutsUsecase();
    healthExportRepository = _FakeHealthExportRepository();
    exportUsecase = _FakeExportDiaryToHealthUsecase(settingsBloc);

    locator.registerSingleton<SettingsBloc>(settingsBloc);
    locator.registerSingleton<GetConfigUsecase>(getConfigUsecase);
    locator.registerSingleton<HealthImportRepository>(healthImportRepository);
    locator.registerSingleton<ImportWorkoutsUsecase>(importWorkoutsUsecase);
    locator.registerSingleton<HealthExportRepository>(healthExportRepository);
    locator.registerSingleton<ExportDiaryToHealthUsecase>(exportUsecase);
    locator.registerSingleton<GetUserUsecase>(_FakeGetUserUsecase(user));
  });

  tearDown(() async {
    await GetIt.instance.reset();
  });

  /// Rewrites the stored config the screen loads from. Positional arguments
  /// mirror ConfigEntity's disclaimer / policy / anonymous-data / theme head.
  void storeConfig({
    required bool healthImportEnabled,
    double? healthWorkoutKcalMultiplier,
    bool healthExportEnabled = false,
  }) {
    getConfigUsecase.config = ConfigEntity(
      true,
      true,
      false,
      AppThemeEntity.system,
      healthImportEnabled: healthImportEnabled,
      healthWorkoutKcalMultiplier: healthWorkoutKcalMultiplier,
      healthExportEnabled: healthExportEnabled,
    );
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_wrap(const HealthSyncScreen()));
    await tester.pumpAndSettle();
  }

  /// Taps the opt-in switch and confirms the disclosure that #926 put in front
  /// of the permission request. Every opt-in goes through it, so the tests that
  /// exercise opting in have to as well.
  Future<void> optIn(WidgetTester tester) async {
    await tester.tap(_byIdentifier('health-sync-auto-import'));
    await tester.pumpAndSettle();
    expect(
      find.byType(HealthDisclosureDialog),
      findsOneWidget,
      reason: 'the platform must not be asked before the user is told',
    );
    await tester.tap(find.text(l10nEn.healthSyncDisclosureContinueAction));
    await tester.pumpAndSettle();
  }

  testWidgets('import is off and the credit slider inert until opted in', (
    tester,
  ) async {
    storeConfig(healthImportEnabled: false);

    await pumpScreen(tester);

    expect(tester.widget<SwitchListTile>(_importSwitch).value, isFalse);
    // A null onChanged is what makes a Slider unusable, so it is the honest
    // assertion for "disabled while import is off".
    expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
    expect(healthImportRepository.requestPermissionsCalls, 0);
    expect(
      find.text(l10nEn.healthSyncSuggestedLabel(suggestedPercent)),
      findsNothing,
    );
  });

  testWidgets('opting in seeds the credit with the suggested multiplier', (
    tester,
  ) async {
    storeConfig(healthImportEnabled: false);
    healthImportRepository.granted = true;

    await pumpScreen(tester);
    await optIn(tester);

    expect(healthImportRepository.requestPermissionsCalls, 1);
    expect(settingsBloc.importEnabledCalls, [true]);
    expect(settingsBloc.multiplierCalls, [suggestedMultiplier]);
    expect(tester.widget<SwitchListTile>(_importSwitch).value, isTrue);
    expect(
      tester.widget<Slider>(find.byType(Slider)).value,
      suggestedMultiplier,
    );
    // Opting in imports straight away rather than waiting for the next
    // app start.
    expect(importWorkoutsUsecase.importNowCalls, 1);
  });

  testWidgets('a denied permission leaves import off and says so', (
    tester,
  ) async {
    storeConfig(healthImportEnabled: false);
    healthImportRepository.granted = false;

    await pumpScreen(tester);
    await optIn(tester);

    expect(tester.widget<SwitchListTile>(_importSwitch).value, isFalse);
    expect(settingsBloc.importEnabledCalls, isEmpty);
    expect(importWorkoutsUsecase.importNowCalls, 0);
    expect(
      find.text(l10nEn.healthSyncPermissionDeniedLabel(healthPlatformName)),
      findsOneWidget,
    );
  });

  testWidgets('the suggestion is offered only when it differs from the '
      'stored credit', (tester) async {
    storeConfig(
      healthImportEnabled: true,
      healthWorkoutKcalMultiplier: ConfigEntity.maxHealthWorkoutKcalMultiplier,
    );

    await pumpScreen(tester);

    expect(
      find.text(l10nEn.healthSyncSuggestedLabel(suggestedPercent)),
      findsOneWidget,
    );
  });

  testWidgets('no suggestion is offered once the credit already matches it', (
    tester,
  ) async {
    storeConfig(
      healthImportEnabled: true,
      healthWorkoutKcalMultiplier: suggestedMultiplier,
    );

    await pumpScreen(tester);

    expect(
      find.text(l10nEn.healthSyncSuggestedLabel(suggestedPercent)),
      findsNothing,
    );
  });

  testWidgets('Import now says how it went, even when nothing was new '
      '(#1368)', (tester) async {
    storeConfig(healthImportEnabled: true);
    importWorkoutsUsecase.importedCount = 0;

    await pumpScreen(tester);
    await tester.tap(_byIdentifier('health-sync-import-now'));
    await tester.pump();
    await tester.pump();

    expect(importWorkoutsUsecase.importNowCalls, 1);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text(l10nEn.healthSyncImportedCountLabel(0)), findsOneWidget);
  });

  group('the screens behind it reload after Import now', () {
    late _RecordingHomeBloc homeBloc;
    late _RecordingDiaryBloc diaryBloc;
    late _RecordingCalendarDayBloc calendarDayBloc;

    setUp(() {
      homeBloc = _RecordingHomeBloc();
      diaryBloc = _RecordingDiaryBloc();
      calendarDayBloc = _RecordingCalendarDayBloc();
      locator.registerSingleton<HomeBloc>(homeBloc);
      locator.registerSingleton<DiaryBloc>(diaryBloc);
      locator.registerSingleton<CalendarDayBloc>(calendarDayBloc);
    });

    Future<void> importNow(WidgetTester tester) async {
      storeConfig(healthImportEnabled: true);
      await pumpScreen(tester);
      await tester.tap(_byIdentifier('health-sync-import-now'));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('when it only updated a workout', (tester) async {
      importWorkoutsUsecase.energyUpdates = 1;
      await importNow(tester);

      expect(homeBloc.events, [isA<LoadItemsEvent>()]);
      expect(diaryBloc.events, [isA<LoadDiaryYearEvent>()]);
      expect(calendarDayBloc.events, [isA<RefreshCalendarDayEvent>()]);
    });

    testWidgets('but not when nothing changed', (tester) async {
      await importNow(tester);

      expect(homeBloc.events, isEmpty);
      expect(diaryBloc.events, isEmpty);
      expect(calendarDayBloc.events, isEmpty);
    });
  });

  testWidgets('Import now asks for patience when Health Connect rate limits '
      'the read', (tester) async {
    storeConfig(healthImportEnabled: true);
    importWorkoutsUsecase.importError = PlatformException(
      code: 'health_connect_rate_limited',
    );

    await pumpScreen(tester);
    await tester.tap(_byIdentifier('health-sync-import-now'));
    await tester.pump();
    await tester.pump();

    expect(
      find.text(l10nEn.healthSyncRateLimitedLabel(healthPlatformName)),
      findsOneWidget,
    );
    expect(
      find.text(l10nEn.healthSyncPermissionDeniedLabel(healthPlatformName)),
      findsNothing,
    );
  });

  testWidgets('any other import failure still points at the access', (
    tester,
  ) async {
    storeConfig(healthImportEnabled: true);
    importWorkoutsUsecase.importError = PlatformException(
      code: 'permission_denied',
    );

    await pumpScreen(tester);
    await tester.tap(_byIdentifier('health-sync-import-now'));
    await tester.pump();
    await tester.pump();

    expect(
      find.text(l10nEn.healthSyncPermissionDeniedLabel(healthPlatformName)),
      findsOneWidget,
    );
  });

  testWidgets('a rate limit while opting in is not called a refusal', (
    tester,
  ) async {
    healthImportRepository.requestError = PlatformException(
      code: 'health_connect_rate_limited',
    );

    await pumpScreen(tester);
    await optIn(tester);

    expect(settingsBloc.importEnabledCalls, isEmpty);
    expect(
      find.text(l10nEn.healthSyncRateLimitedLabel(healthPlatformName)),
      findsOneWidget,
    );
  });

  group('the active calories offer', () {
    const offer = 'health-sync-allow-active-calories';

    testWidgets('is shown only to an opted-in user without the grant', (
      tester,
    ) async {
      healthImportRepository.activeCaloriesMissing = true;
      storeConfig(healthImportEnabled: false);
      await pumpScreen(tester);
      expect(_byIdentifier(offer), findsNothing);

      await tester.pumpWidget(const SizedBox());
      storeConfig(healthImportEnabled: true);
      await pumpScreen(tester);
      expect(_byIdentifier(offer), findsOneWidget);
    });

    testWidgets('comes up right after opting in without the grant', (
      tester,
    ) async {
      storeConfig(healthImportEnabled: false);
      healthImportRepository.activeCaloriesMissing = true;
      await pumpScreen(tester);
      expect(_byIdentifier(offer), findsNothing);

      await optIn(tester);

      expect(settingsBloc.importEnabledCalls, [true]);
      expect(importWorkoutsUsecase.importNowCalls, 1);
      expect(_byIdentifier(offer), findsOneWidget);
    });

    testWidgets('is not shown to someone who holds the grant', (tester) async {
      storeConfig(healthImportEnabled: true);
      await pumpScreen(tester);
      expect(_byIdentifier(offer), findsNothing);
    });

    testWidgets('goes away once granted, and imports again', (tester) async {
      healthImportRepository
        ..activeCaloriesMissing = true
        ..grantsActiveCalories = true;
      storeConfig(healthImportEnabled: true);
      await pumpScreen(tester);

      await tester.tap(_byIdentifier(offer));
      await tester.pumpAndSettle();

      expect(healthImportRepository.requestPermissionsCalls, 1);
      expect(importWorkoutsUsecase.importNowCalls, 1);
      expect(_byIdentifier(offer), findsNothing);
    });

    testWidgets('stays and says where to go when refused', (tester) async {
      healthImportRepository.activeCaloriesMissing = true;
      storeConfig(healthImportEnabled: true);
      await pumpScreen(tester);

      await tester.tap(_byIdentifier(offer));
      await tester.pump();
      await tester.pump();

      expect(importWorkoutsUsecase.importNowCalls, 0);
      expect(_byIdentifier(offer), findsOneWidget);
      expect(
        find.text(
          l10nEn.healthSyncActiveCaloriesDeniedLabel(healthPlatformName),
        ),
        findsOneWidget,
      );
    });

    testWidgets('is left out when the store will not say', (tester) async {
      healthImportRepository.activeCaloriesError = PlatformException(
        code: 'health_connect_unavailable',
      );
      storeConfig(healthImportEnabled: true);
      await pumpScreen(tester);

      expect(_byIdentifier(offer), findsNothing);
      expect(_byIdentifier('health-sync-import-now'), findsOneWidget);
    });
  });

  testWidgets('every interactive widget carries an accessibility identifier', (
    tester,
  ) async {
    storeConfig(
      healthImportEnabled: true,
      healthWorkoutKcalMultiplier: ConfigEntity.maxHealthWorkoutKcalMultiplier,
    );

    await pumpScreen(tester);

    expect(_byIdentifier('health-sync-auto-import'), findsOneWidget);
    expect(_byIdentifier('health-sync-import-now'), findsOneWidget);
    expect(_byIdentifier('health-sync-kcal-multiplier'), findsOneWidget);
    expect(_byIdentifier('health-sync-sources'), findsOneWidget);
    expect(_byIdentifier('health-sync-apply-suggestion'), findsOneWidget);
  });

  // #1756: people expect the movement collected over the day to count, and
  // the activity level that already covers it is on another screen.
  for (final available in [true, false]) {
    testWidgets('says that everyday movement is part of the activity level '
        '(available: $available)', (tester) async {
      storeConfig(healthImportEnabled: false);
      healthImportRepository.available = available;

      await pumpScreen(tester);

      final note = find.text(
        l10nEn.healthSyncEverydayMovementNote(healthPlatformName),
      );
      expect(note, findsOneWidget);
      expect(
        tester.getTopLeft(note).dy,
        greaterThanOrEqualTo(
          tester.getBottomLeft(_byIdentifier('health-sync-auto-import')).dy,
        ),
        reason: 'the question comes up at the import switch',
      );
      expect(
        tester.getBottomLeft(note).dy,
        lessThan(
          tester.getTopLeft(find.text(l10nEn.healthSyncKcalMultiplierLabel)).dy,
        ),
      );
    });
  }

  testWidgets('the everyday movement note is readable on a small screen at '
      '200 % text and by a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    storeConfig(healthImportEnabled: true);
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(_wrap(const HealthSyncScreen()));
    await tester.pumpAndSettle();
    final text = l10nEn.healthSyncEverydayMovementNote(healthPlatformName);
    await tester.scrollUntilVisible(find.text(text), 100);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    // Its own node, so the switch above keeps a short announcement.
    expect(find.bySemanticsLabel(text), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the credit section title cannot overflow its row', (
    tester,
  ) async {
    storeConfig(healthImportEnabled: true);

    // Narrow enough that the label, the percentage and the sources button
    // genuinely compete for the width.
    await tester.binding.setSurfaceSize(const Size(320, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_wrap(const HealthSyncScreen()));
    await tester.pumpAndSettle();

    final title = tester.widget<AutoSizeText>(
      find.widgetWithText(AutoSizeText, l10nEn.healthSyncKcalMultiplierLabel),
    );
    expect(title.maxLines, 1);
    expect(title.minFontSize, lessThan(title.style?.fontSize ?? 16));
    expect(title.overflow, TextOverflow.ellipsis);
    expect(tester.takeException(), isNull);
  });

  // #926: Play's User Data policy wants the disclosure in front of the
  // permission request, resolved by an affirmative action. These pin the part
  // that matters — that a refusal really does ask the platform for nothing.

  testWidgets('cancelling the disclosure asks the platform for nothing', (
    tester,
  ) async {
    storeConfig(healthImportEnabled: false);
    // Granted, so a wrongly-proceeding implementation would succeed loudly
    // rather than be masked by a denial.
    healthImportRepository.granted = true;

    await pumpScreen(tester);
    await tester.tap(_byIdentifier('health-sync-auto-import'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();

    expect(healthImportRepository.requestPermissionsCalls, 0);
    expect(settingsBloc.importEnabledCalls, isEmpty);
    expect(importWorkoutsUsecase.importNowCalls, 0);
    expect(tester.widget<SwitchListTile>(_importSwitch).value, isFalse);
  });

  // A dialog that a stray tap could dismiss into a permission prompt would not
  // be consent, so the barrier has to hold.
  testWidgets('the disclosure ignores a tap outside it', (tester) async {
    storeConfig(healthImportEnabled: false);
    healthImportRepository.granted = true;

    await pumpScreen(tester);
    await tester.tap(_byIdentifier('health-sync-auto-import'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(find.byType(HealthDisclosureDialog), findsOneWidget);
    expect(healthImportRepository.requestPermissionsCalls, 0);
  });

  testWidgets('turning import off discloses nothing', (tester) async {
    storeConfig(healthImportEnabled: true);

    await pumpScreen(tester);
    await tester.tap(_byIdentifier('health-sync-auto-import'));
    await tester.pumpAndSettle();

    expect(find.byType(HealthDisclosureDialog), findsNothing);
    expect(settingsBloc.importEnabledCalls, [false]);
  });

  // The things the disclosure owes a reader. Asserted against the source
  // language so that rewriting the copy for tone cannot quietly drop one of
  // them — which is the failure mode, since they all read as reassurance
  // rather than as requirements.
  //
  // The dialog composes these the same way, gated on [healthStoreReadsBodyFat];
  // composing them here rather than pumping the widget is what lets one test
  // cover both platforms, since the host is neither.
  //
  // Composing them here does NOT check that the dialog composes them the same
  // way — with the gate and the ordering living in `_body`, every assertion
  // below passed against a build whose gate had been deleted outright. The
  // rendered-output test that follows this group is what closes that.
  group('the disclosure covers what it has to cover', () {
    final base = l10nEn.healthSyncDisclosureBody(healthPlatformName);
    final addendum = l10nEn.healthSyncDisclosureBodyFatAddendum(
      healthPlatformName,
    );
    final footer = l10nEn.healthSyncImportDisclosureFooter(healthPlatformName);
    final withoutBodyFat = [base, footer].join('\n\n');
    final withBodyFat = [base, addendum, footer].join('\n\n');

    for (final MapEntry(key: platform, value: body) in {
      'without body fat': withoutBodyFat,
      'with body fat': withBodyFat,
    }.entries) {
      test('$platform: names the store', () {
        expect(
          body,
          contains(healthPlatformName),
          reason: 'must name the store the data comes from',
        );
      });

      test('$platform: says what is read is not written back', () {
        expect(
          body.toLowerCase(),
          contains('written back'),
          reason: 'read-only access is a disclosure element, not a detail',
        );
      });

      test('$platform: does not deny the export its own switch offers', () {
        // The app does write to the store once that is on, so the promise
        // may only cover what the import reads.
        expect(body.toLowerCase(), isNot(contains('nothing is written back')));
        expect(body, contains('only if you turn on their export separately'));
      });

      test('$platform: says nothing leaves the device', () {
        expect(
          body.toLowerCase(),
          contains('stays on this device'),
          reason:
              'that nothing is transmitted is the claim the whole Play '
              'declaration rests on',
        );
      });
    }

    test('the body-fat paragraph discloses what it is read for', () {
      expect(
        addendum,
        contains('body fat'),
        reason:
            'body fat is read as well as workouts, and is the more '
            'sensitive of the two',
      );
      expect(
        withBodyFat.indexOf(addendum),
        allOf(
          greaterThan(withBodyFat.indexOf(base)),
          lessThan(withBodyFat.indexOf(footer)),
        ),
        reason:
            'what is collected belongs before the closing guarantees, not '
            'after the line about turning the feature off',
      );
    });

    // Play refused READ_BODY_FAT as excessive, so a store that is not asked
    // for body fat must not be described as reading it. Over-disclosure is
    // not a policy violation, but it promises a permission row the user will
    // never be shown.
    test('a store that does not read body fat never mentions it', () {
      expect(withoutBodyFat, isNot(contains('body fat')));
      expect(
        l10nEn.healthSyncPermissionDeniedLabel(healthPlatformName),
        isNot(contains('body fat')),
        reason:
            'body fat is not what an import needs, so it is not what a '
            'failed import should ask for',
      );
    });

    // The gate and the paragraph order live in `HealthDisclosureDialog._body`,
    // and the assertions above re-implement that composition instead of
    // observing it — so they hold even if `_body` stops doing it. This asserts
    // the text a user is actually shown.
    //
    // The host is not iOS, so this exercises the Android branch: exactly the
    // one Play refused READ_BODY_FAT for, and the one where claiming to read
    // body fat would be wrong. The iOS branch stays unreachable from a host
    // test until the gate is injectable.
    testWidgets('the dialog renders the composition it claims to', (
      tester,
    ) async {
      storeConfig(healthImportEnabled: false);
      healthImportRepository.granted = true;

      await pumpScreen(tester);
      await tester.tap(_byIdentifier('health-sync-auto-import'));
      await tester.pumpAndSettle();

      expect(find.byType(HealthDisclosureDialog), findsOneWidget);
      expect(
        find.text(withoutBodyFat),
        findsOneWidget,
        reason:
            'the rendered disclosure must be base + footer, in that order, '
            'with no body-fat paragraph on a store that is not asked for it',
      );
      expect(
        find.text(withBodyFat),
        findsNothing,
        reason: 'the body-fat paragraph must not survive the gate here',
      );
    });
  });

  group('the export disclosure covers what it has to cover', () {
    final body = l10nEn.healthSyncExportDisclosureBody(healthPlatformName);
    final footer = l10nEn.healthSyncExportDisclosureFooter(healthPlatformName);

    test('does not promise that what is written stays on this device', () {
      // Apple Health can sync over iCloud, and another app may read it.
      expect('$body $footer', isNot(contains('on this device')));
      expect(
        footer,
        contains('apps you allow to read nutrition, water or weight there'),
      );
      expect(footer, contains('its own backup or sync'));
    });

    test('names everything that is written, and which weights are', () {
      expect(body, contains('the meals, water and weight you log'));
      expect(body, contains('Weights already in your log are not'));
    });

    test('names every nutrient a meal is written with', () {
      for (final nutrient in [
        'energy',
        'carbohydrates',
        'protein',
        'fibre',
        'sugar',
        'saturated fat',
        'sodium',
        'monounsaturated and polyunsaturated fat',
        'trans fat',
        'cholesterol',
        'potassium',
        'magnesium',
        'calcium',
        'iron',
        'zinc',
        'phosphorus',
        'niacin',
        'vitamins A, B6, B12, C and D',
      ]) {
        expect(body, contains(nutrient));
      }
    });

    testWidgets('a store with one permission for all nutrients is not said to '
        'ask for each', (tester) async {
      // The host is not iOS, so this is the Android branch.
      storeConfig(healthImportEnabled: false);
      await pumpScreen(tester);
      await tester.tap(_byIdentifier('health-sync-export'));
      await tester.pumpAndSettle();

      expect(find.text('$body\n\n$footer'), findsOneWidget);
    });

    test('says that a second profile replaces the entries of the first', () {
      expect(body, contains('more than one profile'));
      expect(body, contains('only the entries of the profile that exported'));
    });

    test('says how it ends, and what is left then', () {
      expect(footer, contains('turn this off at any time'));
      expect(footer, contains('Entries already written stay'));
    });

    testWidgets('and the dialog shows both parts', (tester) async {
      storeConfig(healthImportEnabled: false);
      await pumpScreen(tester);
      await tester.tap(_byIdentifier('health-sync-export'));
      await tester.pumpAndSettle();

      expect(find.textContaining(body), findsOneWidget);
      expect(find.textContaining(footer), findsOneWidget);
    });
  });

  group('export', () {
    final exportSwitch = find.descendant(
      of: _byIdentifier('health-sync-export'),
      matching: find.byType(SwitchListTile),
    );

    Future<void> optIn(WidgetTester tester, {required bool confirm}) async {
      await tester.tap(exportSwitch);
      await tester.pumpAndSettle();
      expect(find.byType(HealthDisclosureDialog), findsOneWidget);
      await tester.tap(
        find.text(
          confirm
              ? l10nEn.healthSyncDisclosureContinueAction
              : l10nEn.dialogCancelLabel,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a declined disclosure asks the platform for nothing', (
      tester,
    ) async {
      storeConfig(healthImportEnabled: false);

      await pumpScreen(tester);
      await optIn(tester, confirm: false);

      expect(healthExportRepository.requestPermissionsCalls, 0);
      expect(settingsBloc.exportEnabledCalls, isEmpty);
      expect(tester.widget<SwitchListTile>(exportSwitch).value, isFalse);
    });

    testWidgets('opting in asks for write access, saves, and exports', (
      tester,
    ) async {
      storeConfig(healthImportEnabled: false);

      await pumpScreen(tester);
      await optIn(tester, confirm: true);

      expect(healthExportRepository.requestPermissionsCalls, 1);
      expect(settingsBloc.exportEnabledCalls, [true]);
      expect(exportUsecase.exportNowCalls, 1);
      expect(tester.widget<SwitchListTile>(exportSwitch).value, isTrue);
      // Before the export is on, so that no pass in between takes the days
      // for written.
      expect(exportUsecase.rewrites, [isEmpty]);
    });

    testWidgets('the export stays off when the recent days cannot be put down '
        'to be written again', (tester) async {
      storeConfig(healthImportEnabled: false);
      exportUsecase.rewriteError = StateError('box is closed');

      await pumpScreen(tester);
      await optIn(tester, confirm: true);

      expect(settingsBloc.exportEnabledCalls, isEmpty);
      expect(exportUsecase.exportNowCalls, 0);
      expect(tester.widget<SwitchListTile>(exportSwitch).value, isFalse);
      expect(
        find.text(l10nEn.healthSyncExportFailedLabel(healthPlatformName)),
        findsOneWidget,
      );
    });

    testWidgets('a denied permission leaves export off and says so', (
      tester,
    ) async {
      storeConfig(healthImportEnabled: false);
      healthExportRepository.granted = false;

      await pumpScreen(tester);
      await optIn(tester, confirm: true);

      expect(settingsBloc.exportEnabledCalls, isEmpty);
      expect(exportUsecase.exportNowCalls, 0);
      expect(
        find.text(
          l10nEn.healthSyncExportPermissionDeniedLabel(healthPlatformName),
        ),
        findsOneWidget,
      );
    });

    testWidgets('export can be switched off while the store is unavailable, '
        'but not on', (tester) async {
      healthImportRepository.available = false;
      storeConfig(healthImportEnabled: false, healthExportEnabled: true);

      await pumpScreen(tester);
      await tester.tap(exportSwitch);
      await tester.pumpAndSettle();

      expect(settingsBloc.exportEnabledCalls, [false]);
      expect(find.byType(HealthDisclosureDialog), findsNothing);
      final off = tester.widget<SwitchListTile>(exportSwitch);
      expect(off.value, isFalse);
      expect(off.onChanged, isNull);
    });

    final accessLost = find.text(
      l10nEn.healthSyncExportAccessLostLabel(healthPlatformName),
    );

    testWidgets('the switch says so while access is withdrawn, until the user '
        'comes back from allowing it', (tester) async {
      storeConfig(healthImportEnabled: false, healthExportEnabled: true);
      healthExportRepository.granted = false;

      await pumpScreen(tester);
      expect(accessLost, findsOneWidget);
      expect(healthExportRepository.requestPermissionsCalls, 0);

      healthExportRepository.granted = true;
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(accessLost, findsNothing);
    });

    testWidgets('nothing is said about access while the export is off, or '
        'when the store does not answer', (tester) async {
      storeConfig(healthImportEnabled: false);
      healthExportRepository.granted = false;
      await pumpScreen(tester);
      expect(accessLost, findsNothing);

      await tester.pumpWidget(const SizedBox());
      storeConfig(healthImportEnabled: false, healthExportEnabled: true);
      healthExportRepository.checkError = StateError('no answer');
      await pumpScreen(tester);
      expect(accessLost, findsNothing);
    });

    testWidgets('Export now tells a missing grant from any other failure', (
      tester,
    ) async {
      final denied = l10nEn.healthSyncExportPermissionDeniedLabel(
        healthPlatformName,
      );
      final failed = l10nEn.healthSyncExportFailedLabel(healthPlatformName);
      storeConfig(healthImportEnabled: false, healthExportEnabled: true);
      await pumpScreen(tester);

      exportUsecase.error = const HealthExportPermissionException();
      await tester.tap(_byIdentifier('health-sync-export-now'));
      await tester.pumpAndSettle();
      expect(find.text(denied), findsOneWidget);
      expect(find.text(failed), findsNothing);
      ScaffoldMessenger.of(
        tester.element(find.byType(ListView)),
      ).removeCurrentSnackBar();
      await tester.pumpAndSettle();

      exportUsecase.error = StateError('rate limited');
      await tester.tap(_byIdentifier('health-sync-export-now'));
      await tester.pumpAndSettle();
      expect(find.text(failed), findsOneWidget);
      expect(find.text(denied), findsNothing);
    });
  });
}
