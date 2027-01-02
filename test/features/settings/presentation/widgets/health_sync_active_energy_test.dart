import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:opennutritracker/core/data/repository/health_import_repository.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/refresh_active_energy_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_sync_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/fake_reload_blocs.dart';
import '../../../../helpers/test_l10n.dart';

/// The switch on the Health sync screen that makes the calorie goal from
/// active energy (#1756).
void main() {
  // The screen names the store of the platform it runs on, and a test runs on
  // neither.
  final platform = healthPlatformName;
  const measured = ActiveEnergyReading.measured(650);

  late _Config config;
  late _Refresh refresh;
  late ReloadRecorder reloads;

  setUpAll(initializeDateFormatting);

  setUp(() {
    config = _Config();
    refresh = _Refresh(config);
    reloads = ReloadRecorder()
      ..register()
      ..registerHome();
    locator
      ..registerSingleton<GetConfigUsecase>(config)
      ..registerSingleton<HealthImportRepository>(_ImportRepository())
      ..registerSingleton<RefreshActiveEnergyUsecase>(refresh);
  });

  tearDown(locator.reset);

  Finder byIdentifier(String identifier) => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics && widget.properties.identifier == identifier,
  );
  final theSwitch = find.descendant(
    of: byIdentifier('health-sync-active-energy'),
    matching: find.byType(Switch),
  );

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(400, 1400),
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          builder: (_, child) => MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: const HealthSyncScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool isOn(WidgetTester tester) => tester.widget<Switch>(theSwitch).value;

  Future<void> accept(WidgetTester tester) async {
    await tester.tap(theSwitch);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.healthSyncDisclosureContinueAction));
    await tester.pumpAndSettle();
  }

  testWidgets('is not there where active energy cannot be read, as on '
      'Android', (tester) async {
    await locator.unregister<RefreshActiveEnergyUsecase>();
    await open(tester);
    expect(theSwitch, findsNothing);
    expect(find.textContaining('active energy'), findsNothing);
  });

  testWidgets('explains itself before anything is asked for, and Cancel '
      'leaves it off', (tester) async {
    await open(tester);
    expect(isOn(tester), isFalse);
    expect(find.text(l10nEn.healthSyncActiveEnergyNote(platform)), findsOne);

    await tester.tap(theSwitch);
    await tester.pumpAndSettle();
    expect(
      find.text(l10nEn.healthSyncActiveEnergyDisclosureTitle),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        l10nEn.healthSyncActiveEnergyDisclosureBody(platform),
      ),
      findsOneWidget,
    );
    expect(refresh.calls, isEmpty);

    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(refresh.calls, isEmpty);
    expect(isOn(tester), isFalse);
    expect(reloads.log, isEmpty);
  });

  testWidgets('goes on, shows the value, and the new goal is shown '
      'everywhere', (tester) async {
    refresh.found = measured;
    await open(tester);
    await accept(tester);

    expect(refresh.calls, ['turnOn']);
    expect(isOn(tester), isTrue);
    expect(
      find.text(l10nEn.healthSyncActiveEnergyTodayLabel('650 kcal')),
      findsOneWidget,
    );
    expect(reloads.log, [
      'LoadItemsEvent',
      'LoadDiaryYearEvent',
      'RefreshCalendarDayEvent',
      'RefreshTrendsEvent',
    ]);
  });

  testWidgets('says why there is no value, as after "Don\'t Allow"', (
    tester,
  ) async {
    await open(tester);
    await accept(tester);
    expect(isOn(tester), isTrue);
    expect(
      find.text(
        '${l10nEn.kcalGoalInfoActiveEnergyFallbackNoData} '
        '${l10nEn.kcalGoalInfoActiveEnergyFallbackNote}',
      ),
      findsOneWidget,
    );
  });

  for (final (how, arrange) in [
    ('cannot be shown', () => refresh.opens = false),
    ('fails', () => refresh.error = StateError('disk full')),
  ]) {
    testWidgets('stays off and says so when the permission sheet $how', (
      tester,
    ) async {
      arrange();
      await open(tester);
      await accept(tester);
      expect(isOn(tester), isFalse);
      expect(
        find.text(l10nEn.healthSyncActiveEnergyFailedLabel(platform)),
        findsOneWidget,
      );
      // And can be tried again.
      expect(tester.widget<Switch>(theSwitch).onChanged, isNotNull);
    });
  }

  testWidgets('goes off without a question', (tester) async {
    config.turnOn(measured);
    await open(tester);
    expect(isOn(tester), isTrue);

    await tester.tap(theSwitch);
    await tester.pumpAndSettle();
    expect(refresh.calls, ['turnOff']);
    expect(isOn(tester), isFalse);
    expect(reloads.log, contains('LoadItemsEvent'));
  });

  testWidgets('cannot be tapped twice while the permission sheet is '
      'up', (tester) async {
    refresh.gate = Completer();
    await open(tester);
    await accept(tester);
    expect(tester.widget<Switch>(theSwitch).onChanged, isNull);

    refresh.gate!.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(theSwitch).onChanged, isNotNull);
  });

  testWidgets('a screen closed meanwhile still reloads Home', (tester) async {
    refresh.gate = Completer();
    await open(tester);
    await accept(tester);
    await tester.pumpWidget(const SizedBox());
    refresh.gate!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(reloads.log, contains('LoadItemsEvent'));
  });

  testWidgets('with a goal of the user\'s own it says that it is not in '
      'use', (tester) async {
    config
      ..turnOn(measured)
      ..fixedGoal = 2000;
    await open(tester);
    expect(
      find.text(l10nEn.healthSyncActiveEnergyOwnGoalLabel),
      findsOneWidget,
    );
    // Imported workouts do count then.
    expect(
      find.text(l10nEn.healthSyncEverydayMovementNote(platform)),
      findsOneWidget,
    );
  });

  testWidgets('the note at the import says that workouts are not added to a '
      'goal from active energy', (tester) async {
    config.turnOn(measured);
    await open(tester);
    expect(
      find.text(l10nEn.healthSyncActiveEnergyWorkoutsNote(platform)),
      findsOneWidget,
    );
    expect(
      find.text(l10nEn.healthSyncEverydayMovementNote(platform)),
      findsNothing,
    );
  });

  testWidgets('reads again when the user comes back from the Health '
      'app', (tester) async {
    config.turnOn(
      const ActiveEnergyReading.missing(ActiveEnergyFallback.noData),
    );
    await open(tester);
    refresh.found = measured;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(
      find.text(l10nEn.healthSyncActiveEnergyTodayLabel('650 kcal')),
      findsOneWidget,
    );
    expect(reloads.log, contains('LoadItemsEvent'));
  });

  testWidgets('fits a small phone at twice the text size, dialog '
      'included', (tester) async {
    await open(tester, size: const Size(320, 568), textScale: 2);
    await tester.scrollUntilVisible(
      theSwitch,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(theSwitch);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

class _Config extends Fake implements GetConfigUsecase {
  bool enabled = false;
  double? fixedGoal;
  ActiveEnergyReading? reading;

  void turnOn(ActiveEnergyReading reading) {
    enabled = true;
    this.reading = reading;
  }

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    userFixedKcalGoal: fixedGoal,
    activeEnergyGoalEnabled: enabled,
    activeEnergyOfDay: reading == null
        ? null
        : ActiveEnergyOfDay(
            day: DayBoundaryCalc.currentLogicalDayMinutes(0).toParsedDay(),
            dayStartMinutes: 0,
            reading: reading!,
          ),
  );
}

class _Refresh extends Fake implements RefreshActiveEnergyUsecase {
  _Refresh(this._config);

  final _Config _config;
  final calls = <String>[];
  ActiveEnergyReading found = const ActiveEnergyReading.missing(
    ActiveEnergyFallback.noData,
  );
  bool opens = true;
  Object? error;
  Completer<void>? gate;

  @override
  Future<bool> refresh() async {
    final changed = _config.enabled && _config.reading != found;
    if (changed) _config.reading = found;
    return changed;
  }

  @override
  Future<bool> turnOn() async {
    calls.add('turnOn');
    await gate?.future;
    if (error case final error?) throw error;
    if (opens) _config.turnOn(found);
    return opens;
  }

  @override
  Future<void> turnOff() async {
    calls.add('turnOff');
    _config
      ..enabled = false
      ..reading = null;
  }
}

class _ImportRepository extends Fake implements HealthImportRepository {
  @override
  Future<bool> isAvailable() async => true;
}
