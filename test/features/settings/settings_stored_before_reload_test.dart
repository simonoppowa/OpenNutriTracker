import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/set_day_boundary_usecase.dart';
import 'package:opennutritracker/core/styles/accent_colors.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/accent_colour_screen.dart';
import 'package:opennutritracker/features/settings/settings_screen.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_daily_totals_service.dart';
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/test_l10n.dart';

const _diskFull = FileSystemException('No space left on device');

/// A box whose writes the test finishes by hand.
///
/// Like Hive's own, it answers reads with a new value as soon as the write
/// starts, runs writes in order, and goes back to the value before when one
/// fails.
class _HeldBox extends Fake implements Box<ConfigDBO> {
  ConfigDBO _stored = ConfigDBO.empty();
  final List<({ConfigDBO value, Completer<void> done})> _writes = [];

  /// Off for the box a test does not hold back.
  bool held = true;

  /// What a restart would read.
  ConfigDBO get stored => _stored;

  int get running => _writes.length;

  @override
  ConfigDBO? get(dynamic key, {ConfigDBO? defaultValue}) =>
      _writes.isEmpty ? _stored : _writes.last.value;

  @override
  Future<void> put(dynamic key, ConfigDBO value) {
    if (!held) {
      _stored = value;
      return Future.value();
    }
    final write = (value: value, done: Completer<void>());
    _writes.add(write);
    return write.done.future;
  }

  void finishNext() {
    final write = _writes.removeAt(0);
    _stored = write.value;
    write.done.complete();
  }

  void failNext() => _writes.removeAt(0).done.completeError(_diskFull);
}

class _FakeCache extends Fake implements RemoteSearchCacheDataSource {
  @override
  int get count => 0;

  @override
  Future<int> getStorageSizeBytes() async => 0;
}

class _FakeAddTrackedDay extends Fake implements AddTrackedDayUsecase {}

class _FakeKcalGoal extends Fake implements GetKcalGoalUsecase {}

class _FakeMacroGoal extends Fake implements GetMacroGoalUsecase {}

class _FakeGetTrackedDay extends Fake implements GetTrackedDayUsecase {}

class _FakeSetDayBoundary extends Fake implements SetDayBoundaryUsecase {}

class _FakeProbeRunner extends Fake implements AiEndpointProbeRunner {}

class _ProfileBloc extends Fake implements ProfileBloc {
  _ProfileBloc(this._log);

  final List<String> _log;

  @override
  void add(ProfileEvent event) => _log.add(event.runtimeType.toString());
}

class _TrendsBloc extends Fake implements TrendsBloc {
  _TrendsBloc(this._log);

  final List<String> _log;

  @override
  TrendsState get state => TrendsInitial();

  @override
  void add(TrendsEvent event) => _log.add(event.runtimeType.toString());
}

/// Nothing is configured.
class _EmptyStorage extends Fake implements FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => null;
}

/// One setting on the Settings screen: how to change it, what has to hold
/// while the write runs, and what the app shows for the first and the new
/// value.
typedef _Setting = ({
  Future<void> Function(WidgetTester tester) change,
  void Function(WidgetTester tester) expectWaiting,
  void Function(WidgetTester tester) expectOld,
  void Function(WidgetTester tester) expectNew,
});

void main() {
  late _HeldBox box;
  late SettingsBloc settingsBloc;
  late ThemeModeProvider theme;
  late EnergyUnitProvider energyUnit;
  late List<SettingsState> reloads;
  late List<String> otherReloads;
  late List<Object> saveErrors;

  /// A save that fails reports its error to the zone of the tap.
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await runZonedGuarded(
      () => tester.tap(finder),
      (error, _) => saveErrors.add(error),
    );
    await tester.pumpAndSettle();
  }

  /// Everything the settings touch is real down to the box.
  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1200, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PackageInfo.setMockInitialValues(
      appName: 'OpenNutriTracker',
      packageName: 'test',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );

    // The settings under test live in the box all profiles share.
    box = _HeldBox();
    final config = ConfigRepository(
      ConfigDataSource(
        FakeHiveDBProvider(
          appConfigBox: box,
          configBox: _HeldBox()..held = false,
        ),
      ),
    );
    settingsBloc = SettingsBloc(
      GetConfigUsecase(config),
      AddConfigUsecase(config),
      _FakeAddTrackedDay(),
      _FakeKcalGoal(),
      _FakeMacroGoal(),
      _FakeCache(),
      _FakeGetTrackedDay(),
      _FakeSetDayBoundary(),
    );
    theme = ThemeModeProvider(appTheme: AppThemeEntity.system);
    energyUnit = EnergyUnitProvider();

    final recorder = ReloadRecorder()
      ..register()
      ..registerHome();
    otherReloads = recorder.log;
    await locator.unregister<TrendsBloc>();
    locator
      ..registerSingleton<TrendsBloc>(_TrendsBloc(otherReloads))
      ..registerSingleton<ProfileBloc>(_ProfileBloc(otherReloads))
      ..registerSingleton<SettingsBloc>(settingsBloc)
      ..registerSingleton<DailyTotalsService>(FakeDailyTotalsService())
      ..registerSingleton<AiCredentialStorage>(
        AiCredentialStorage(_EmptyStorage()),
      )
      ..registerSingleton<AiEndpointProbeRunner>(_FakeProbeRunner());

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: theme),
          ChangeNotifierProvider.value(value: energyUnit),
        ],
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          locale: const Locale('en'),
          home: screen,
        ),
      ),
    );
    await tester.pumpAndSettle();
    reloads = [];
    saveErrors = [];
    final sub = settingsBloc.stream.listen(reloads.add);
    addTearDown(sub.cancel);
  }

  tearDown(() async => locator.reset());

  _Setting toggle(String title, {required bool startsOn}) {
    Finder tile() => find.widgetWithText(SwitchListTile, title);
    bool isOn(WidgetTester tester) =>
        tester.widget<SwitchListTile>(tile()).value;
    return (
      change: (tester) async {
        await tap(tester, tile());
      },
      expectWaiting: (tester) {
        expect(reloads, isEmpty);
        expect(isOn(tester), startsOn);
      },
      expectOld: (tester) => expect(isOn(tester), startsOn),
      expectNew: (tester) => expect(isOn(tester), !startsOn),
    );
  }

  Future<void> choose(WidgetTester tester, String title, String option) async {
    await tap(tester, find.text(title));
    await tap(
      tester,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(option),
      ),
    );
    await tap(tester, find.text(l10nEn.dialogOKLabel));
  }

  _Setting choice(
    String title, {
    required String from,
    required String to,
    void Function(bool changed)? expectApplied,
  }) {
    void expectTile(String shown) => expect(
      find.descendant(
        of: find.ancestor(
          of: find.text(title),
          matching: find.byType(ListTile),
        ),
        matching: find.text(shown),
      ),
      findsOneWidget,
    );
    return (
      change: (tester) => choose(tester, title, to),
      // The dialog closing reloads this screen by itself, so its row may
      // change early. The rest of the app may not.
      expectWaiting: (_) => expectApplied?.call(false),
      expectOld: (_) {
        expectTile(from);
        expectApplied?.call(false);
      },
      expectNew: (_) {
        expectTile(to);
        expectApplied?.call(true);
      },
    );
  }

  void expectTheme(AppThemeEntity expected) {
    expect(theme.appTheme, expected);
    expect((settingsBloc.state as SettingsLoadedState).appTheme, expected);
  }

  final settings = <String, _Setting>{
    'raw food units': toggle(
      l10nEn.settingsDefaultToRawFoodUnitsLabel,
      startsOn: false,
    ),
    'activity tracking': toggle(
      l10nEn.settingsShowActivityTracking,
      startsOn: true,
    ),
    'micronutrients': toggle(
      l10nEn.settingsShowMicronutrientsLabel,
      startsOn: false,
    ),
    'food units': choice(
      l10nEn.settingsFoodUnitsLabel,
      from: l10nEn.settingsFoodUnitsMetric,
      to: l10nEn.settingsFoodUnitsImperial,
    ),
    'height units': choice(
      l10nEn.settingsHeightUnitsLabel,
      from: l10nEn.settingsHeightUnitsMetric,
      to: l10nEn.settingsHeightUnitsImperial,
    ),
    'body weight unit': choice(
      l10nEn.settingsBodyWeightUnitLabel,
      from: l10nEn.kgLabel,
      to: l10nEn.stLabel,
    ),
    'energy unit': choice(
      l10nEn.settingsEnergyUnitLabel,
      from: l10nEn.energyUnitKcalLabel,
      to: l10nEn.energyUnitKjLabel,
      expectApplied: (changed) => expect(
        energyUnit.energyUnit,
        changed ? EnergyUnit.kJ : EnergyUnit.kcal,
      ),
    ),
    'energy unit, Wh': choice(
      l10nEn.settingsEnergyUnitLabel,
      from: l10nEn.energyUnitKcalLabel,
      to: l10nEn.energyUnitWhLabel,
      expectApplied: (changed) => expect(
        energyUnit.energyUnit,
        changed ? EnergyUnit.wh : EnergyUnit.kcal,
      ),
    ),
    // The row does not say which theme is set.
    'theme': (
      change: (tester) => choose(
        tester,
        l10nEn.settingsThemeLabel,
        l10nEn.settingsThemeDarkLabel,
      ),
      expectWaiting: (_) => expect(theme.appTheme, AppThemeEntity.system),
      expectOld: (_) => expectTheme(AppThemeEntity.system),
      expectNew: (_) => expectTheme(AppThemeEntity.dark),
    ),
  };

  for (final MapEntry(key: name, value: setting) in settings.entries) {
    group(name, () {
      testWidgets('is stored before anything reads it back', (tester) async {
        await pump(tester, const SettingsScreen());
        setting.expectOld(tester);

        await setting.change(tester);
        expect(box.running, 1);
        expect(otherReloads, isEmpty);
        setting.expectWaiting(tester);

        reloads.clear();
        box.finishNext();
        await tester.pumpAndSettle();
        expect(reloads.last, isA<SettingsLoadedState>());
        setting.expectNew(tester);
      });

      testWidgets('stays as it was when it cannot be stored', (tester) async {
        await pump(tester, const SettingsScreen());

        await setting.change(tester);
        box.failNext();
        await tester.pumpAndSettle();

        // Reported like any other failed save, not swallowed.
        expect(saveErrors, [_diskFull]);
        expect(otherReloads, isEmpty);
        setting.expectOld(tester);

        // And it can be tried again.
        await setting.change(tester);
        box.finishNext();
        await tester.pumpAndSettle();
        setting.expectNew(tester);
      });
    });
  }

  testWidgets('a switch flipped twice ends where it began', (tester) async {
    final setting = settings['micronutrients']!;
    await pump(tester, const SettingsScreen());

    await setting.change(tester);
    box.finishNext();
    await tester.pumpAndSettle();
    await setting.change(tester);
    box.finishNext();
    await tester.pumpAndSettle();

    setting.expectOld(tester);
    expect(box.stored.showMicronutrients, isFalse);
  });

  group('two quick theme changes', () {
    Future<void> changeTwice(WidgetTester tester) async {
      await pump(tester, const SettingsScreen());
      await choose(
        tester,
        l10nEn.settingsThemeLabel,
        l10nEn.settingsThemeDarkLabel,
      );
      await choose(
        tester,
        l10nEn.settingsThemeLabel,
        l10nEn.settingsThemeLightLabel,
      );
      expect(box.running, 2);
    }

    testWidgets('leave the second one', (tester) async {
      await changeTwice(tester);
      box.finishNext();
      await tester.pumpAndSettle();
      box.finishNext();
      await tester.pumpAndSettle();
      expectTheme(AppThemeEntity.light);
    });

    testWidgets('leave the second one when only the first fails', (
      tester,
    ) async {
      await changeTwice(tester);
      box.failNext();
      await tester.pumpAndSettle();
      expect(saveErrors, [_diskFull]);
      box.finishNext();
      await tester.pumpAndSettle();
      expectTheme(AppThemeEntity.light);
    });

    testWidgets('leave the first one when only the second fails', (
      tester,
    ) async {
      await changeTwice(tester);
      box.finishNext();
      await tester.pumpAndSettle();
      box.failNext();
      await tester.pumpAndSettle();
      expect(saveErrors, [_diskFull]);
      expectTheme(AppThemeEntity.dark);
    });
  });

  testWidgets('the theme dialog does not wait for the write, and the theme '
      'changes in the frame after it', (tester) async {
    await pump(tester, const SettingsScreen());
    await choose(
      tester,
      l10nEn.settingsThemeLabel,
      l10nEn.settingsThemeDarkLabel,
    );
    expect(box.running, 1);
    expect(find.byType(AlertDialog), findsNothing);

    box.finishNext();
    await tester.pump();
    expect(theme.appTheme, AppThemeEntity.dark);
  });

  for (final name in ['energy unit', 'theme']) {
    testWidgets('$name is applied after Settings was left during the write', (
      tester,
    ) async {
      await pump(tester, const SettingsScreen());
      await settings[name]!.change(tester);
      await tester.pumpWidget(const SizedBox());

      box.finishNext();
      await tester.pumpAndSettle();
      if (name == 'theme') {
        expect(theme.appTheme, AppThemeEntity.dark);
      } else {
        expect(energyUnit.energyUnit, EnergyUnit.kJ);
      }
    });
  }

  group('accent colour', () {
    final argb = accentPresetColors[3].toARGB32();

    Finder preset(int index) =>
        find.bySemanticsIdentifier('accent-preset-0$index');
    Finder ticked(int index) => find.descendant(
      of: preset(index),
      matching: find.byIcon(Icons.check_rounded),
    );

    /// One pick stores the colour and the Material You choice.
    Future<void> finishPick(WidgetTester tester) async {
      box
        ..finishNext()
        ..finishNext();
      await tester.pumpAndSettle();
    }

    testWidgets('is stored before anything reads it back', (tester) async {
      await pump(tester, const AccentColourScreen());

      await tap(tester, preset(3));
      expect(reloads, isEmpty);
      expect(theme.accentColor, isNull);
      expect(theme.useMaterialYou, isTrue);

      await finishPick(tester);
      expect(theme.accentColor, argb);
      expect(theme.useMaterialYou, isFalse);
      expect(ticked(3), findsOneWidget);
    });

    testWidgets('stays as it was when it cannot be stored', (tester) async {
      await pump(tester, const AccentColourScreen());

      await tap(tester, preset(3));
      box
        ..failNext()
        ..failNext();
      await tester.pumpAndSettle();

      expect(saveErrors, [_diskFull]);
      expect(theme.accentColor, isNull);
      expect(theme.useMaterialYou, isTrue);
      expect(ticked(3), findsNothing);
    });

    testWidgets('two quick picks leave the second one', (tester) async {
      await pump(tester, const AccentColourScreen());

      await tap(tester, preset(3));
      await tap(tester, preset(4));
      await finishPick(tester);
      await finishPick(tester);

      expect(theme.accentColor, accentPresetColors[4].toARGB32());
      expect(ticked(3), findsNothing);
      expect(ticked(4), findsOneWidget);
    });

    testWidgets('Material You right after a colour wins', (tester) async {
      await pump(tester, const AccentColourScreen());

      await tap(tester, preset(3));
      await tap(
        tester,
        find.bySemanticsIdentifier('accent-option-material-you'),
      );
      await finishPick(tester);
      await finishPick(tester);

      expect(box.stored.useMaterialYou, isTrue);
      expect(box.stored.accentColor, isNull);
      expect(theme.useMaterialYou, isTrue);
      expect(theme.accentColor, isNull);
      expect(ticked(3), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('is applied after the screen was left during the write', (
      tester,
    ) async {
      await pump(tester, const AccentColourScreen());
      await tap(tester, preset(3));
      await tester.pumpWidget(const SizedBox());

      await finishPick(tester);
      expect(theme.accentColor, argb);
      expect(theme.useMaterialYou, isFalse);
    });
  });
}
