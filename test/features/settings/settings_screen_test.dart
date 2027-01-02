import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_all_user_data_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/l10n/shipped_locales.dart';
import 'package:opennutritracker/core/styles/accent_colors.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/compact_layout_provider.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/probe_ai_endpoint_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary_import/domain/usecase/import_diary_history_usecase.dart';
import 'package:opennutritracker/features/diary_import/presentation/diary_import_cubit.dart';
import 'package:opennutritracker/features/diary_import/presentation/diary_import_screen.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/tip_jar_cubit.dart';
import 'package:opennutritracker/features/settings/presentation/support/support_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_sync_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/settings_rows.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/ai_assist_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/trends_chart_order_screen.dart';
import 'package:opennutritracker/features/settings/settings_screen.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_daily_totals_service.dart';
import '../../helpers/fake_tip_store.dart';
import '../../helpers/test_l10n.dart';

/// A loaded settings screen without the config box behind it.
///
/// The screen only ever reads the state and posts `LoadSettingsEvent`, so a
/// bloc that answers with one fixed loaded state renders exactly what the
/// real one renders — and skips Hive, `package_info`, and the cache size
/// read, none of which are what these tests are about.
class _FakeSettingsBloc extends Fake implements SettingsBloc {
  _FakeSettingsBloc({
    this.accentColor,
    this.useMaterialYou = false,
    this.customTrackersEnabled = false,
    this.streakRestDays = false,
  });

  final int? accentColor;
  final bool useMaterialYou;
  final bool customTrackersEnabled;
  final bool streakRestDays;

  @override
  SettingsState get state => SettingsLoadedState(
    '1.0.0',
    false,
    AppThemeEntity.system,
    false,
    accentColor: accentColor,
    useMaterialYou: useMaterialYou,
    customTrackersEnabled: customTrackersEnabled,
    streakRestDays: streakRestDays,
  );

  @override
  Stream<SettingsState> get stream => const Stream<SettingsState>.empty();

  @override
  void add(SettingsEvent event) {}

  /// Held open by the tests, so a reload sent before the flag is stored
  /// shows up. Made on the call, inside the test's fake-async zone; one
  /// made in setUp would complete outside it.
  Completer<void>? mealMacrosSaved;

  @override
  Future<void> setShowMealMacros(bool showMealMacros) =>
      (mealMacrosSaved = Completer<void>()).future;

  Completer<void>? energyAndMacrosSaved;
  bool? energyAndMacros;

  @override
  Future<void> setShowEnergyAndMacros(bool showEnergyAndMacros) {
    energyAndMacros = showEnergyAndMacros;
    return (energyAndMacrosSaved = Completer<void>()).future;
  }

  final savedCustomTrackers = <bool>[];
  Completer<void>? customTrackersSaved;

  @override
  Future<void> setCustomTrackersEnabled(bool enabled) {
    savedCustomTrackers.add(enabled);
    return (customTrackersSaved = Completer<void>()).future;
  }

  final savedStreakRestDays = <bool>[];
  Completer<void>? streakRestDaysSaved;

  @override
  Future<void> setStreakRestDays(bool enabled) {
    savedStreakRestDays.add(enabled);
    return (streakRestDaysSaved = Completer<void>()).future;
  }

  final List<bool> compactLayouts = [];
  Completer<void>? compactLayoutSaved;

  @override
  Future<void> setCompactLayout(bool value) {
    compactLayouts.add(value);
    return (compactLayoutSaved = Completer<void>()).future;
  }

  Completer<void>? mealTargetsSaved;
  bool? mealTargetsValue;

  @override
  Future<void> setShowMealKcalTargets(bool show) {
    mealTargetsValue = show;
    return (mealTargetsSaved = Completer<void>()).future;
  }
}

/// The screen resolves these in `initState` and only calls them from
/// controls no test here touches.
class _FakeProfileBloc extends Fake implements ProfileBloc {}

class _FakeHomeBloc extends Fake implements HomeBloc {
  final List<HomeEvent> added = [];

  @override
  void add(HomeEvent event) => added.add(event);
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  final List<DiaryEvent> added = [];

  @override
  void add(DiaryEvent event) => added.add(event);
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  final List<CalendarDayEvent> added = [];

  @override
  void add(CalendarDayEvent event) => added.add(event);
}

class _FakeTrendsBloc extends Fake implements TrendsBloc {
  final List<TrendsEvent> added = [];

  @override
  void add(TrendsEvent event) => added.add(event);
}

class _FakeImportDiaryHistoryUsecase extends Fake
    implements ImportDiaryHistoryUsecase {}

/// Nothing is configured, which is the state a user arrives in from a
/// rejected key or a refused destination.
class _EmptyStorage implements FlutterSecureStorage {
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

  /// Dropped, so the store stays empty. The dialog's Cancel puts the
  /// provider tag back on its way out, and a write that threw would leave
  /// the dialog open.
  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {}

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A keystore that keeps what it is given, for the one test that reads back
/// what the screen wrote.
class _MemoryStorage implements FlutterSecureStorage {
  final store = <String, String>{};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      store.remove(key);
    } else {
      store[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store.remove(key);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The runner is real; only the thing that would talk to a server is not.
/// Nothing here presses the check, so it is never asked anything.
class _FakeProber extends Fake implements AiEndpointProber {}

class _FakeHiveDBProvider extends Fake implements HiveDBProvider {
  @override
  String activeProfileId = 'a';
}

/// A wipe the test ends, saying whether the health store is clean.
class _FakeDeleteAllUserDataUsecase extends Fake
    implements DeleteAllUserDataUsecase {
  final wiped = Completer<bool>();

  @override
  Future<bool> deleteAll() => wiped.future;
}

void _register({FlutterSecureStorage? storage}) {
  final getIt = GetIt.instance;
  getIt.registerSingleton<DailyTotalsService>(FakeDailyTotalsService());
  getIt.registerSingleton<SettingsBloc>(_FakeSettingsBloc());
  getIt.registerSingleton<ProfileBloc>(_FakeProfileBloc());
  getIt.registerSingleton<HomeBloc>(_FakeHomeBloc());
  getIt.registerSingleton<DiaryBloc>(_FakeDiaryBloc());
  getIt.registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc());
  getIt.registerSingleton<TrendsBloc>(_FakeTrendsBloc());
  final credentials = AiCredentialStorage(storage ?? _EmptyStorage());
  getIt.registerSingleton<AiCredentialStorage>(credentials);
  getIt.registerSingleton<AiEndpointProbeRunner>(
    AiEndpointProbeRunner(credentials, _FakeProber()),
  );
}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

/// Pushes the settings route the way the app does, so the screen reads its
/// arguments off a real `ModalRoute` rather than a constructor.
Widget _app({Object? arguments}) => MaterialApp(
  localizationsDelegates: const [
    S.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: S.supportedLocales,
  initialRoute: NavigationOptions.settingsRoute,
  onGenerateRoute: (settings) => MaterialPageRoute<void>(
    settings: RouteSettings(name: settings.name, arguments: arguments),
    builder: (_) => const SettingsScreen(),
  ),
);

void main() {
  // A handset, because the point of #852 is where the AI row sits on one.
  setUp(() => _register());
  tearDown(() async => locator.reset());

  group('the embedded form is not a scrollable (#974)', () {
    /// The You tab hosts the screen inside its own scrollable, so anything
    /// scrollable here is a viewport nested in a viewport.
    Widget embeddedIn(Widget child) => MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

    testWidgets('embedded, it creates no viewport of its own', (tester) async {
      // The fix, stated as the thing that can be checked without a device.
      //
      // It used to be a `ListView` with `shrinkWrap` and
      // `NeverScrollableScrollPhysics`: a viewport that cannot scroll,
      // inside the You tab's viewport that can. Rows outside the outer
      // viewport are flagged `isHidden`, and which of them cleared depended
      // on the outer list's offset — flung, it jumps in large
      // non-overlapping steps, and four rows in the middle were never
      // uncovered for a screen reader.
      //
      // The device behaviour cannot be reproduced here: a widget test
      // scrolls to a computed offset, which a fling never rests at. So this
      // pins the structural property the fix rests on instead, and says so
      // rather than implying wider cover.
      await tester.pumpWidget(
        embeddedIn(const SettingsScreen(embedded: true)),
      );
      await tester.pumpAndSettle();

      final scrollables = tester.widgetList(find.byType(Scrollable));
      expect(
        scrollables,
        hasLength(1),
        reason: 'only the host scrollable — the embedded settings must add '
            'none of its own',
      );
    });

    testWidgets('pushed, it still scrolls itself', (tester) async {
      // The other half: the standalone screen is the one that must keep its
      // viewport, and it is the arrangement that was always reachable.
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      expect(find.byType(Scrollable), findsWidgets);
      expect(
        tester.widget<ListView>(find.byType(ListView).first).physics,
        isNot(isA<NeverScrollableScrollPhysics>()),
      );
    });
  });

  for (final (accent, materialYou, subtitle) in [
    (originalGreen.toARGB32(), false, l10nEn.settingsAccentOriginalGreen),
    (0xFFE53935, false, l10nEn.settingsAccentSubtitleCustom),
    (null, false, l10nEn.settingsAccentSubtitleDefault),
    (
      originalGreen.toARGB32(),
      true,
      l10nEn.settingsAccentSubtitleMaterialYou,
    ),
  ]) {
    testWidgets('the accent row says "$subtitle" (#523)', (tester) async {
      // Tall, so the lazy list builds the row.
      tester.view.physicalSize = const Size(1200, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await locator.unregister<SettingsBloc>();
      locator.registerSingleton<SettingsBloc>(
        _FakeSettingsBloc(accentColor: accent, useMaterialYou: materialYou),
      );
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text(l10nEn.settingsAccentColourTitle),
            matching: find.byType(SettingsTile),
          ),
          matching: find.text(subtitle),
        ),
        findsOneWidget,
      );
    });
  }

  testWidgets('the AI row is nowhere near the top of a plain Settings', (
    tester,
  ) async {
    // The premise of #852, pinned so the fix cannot be read as cosmetic: on
    // a Pixel-sized screen the Data group is far enough down that the tile
    // is not even built, let alone visible. A user sent here by the notice
    // has to scroll past four category groups to find the one control that
    // answers their failure.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.settingsAiAssistLabel), findsNothing);
    expect(find.byType(AiAssistDialog), findsNothing);
  });

  testWidgets('asked for the AI settings, it opens the AI dialog', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(arguments: const SettingsScreenArguments(openAiAssist: true)),
    );
    await tester.pumpAndSettle();

    expect(
      find.byType(AiAssistDialog),
      findsOneWidget,
      reason: 'the caller named the control the user came to change',
    );
  });

  testWidgets('the dialog is opened once, not on every rebuild', (
    tester,
  ) async {
    // `didChangeDependencies` runs again for a theme change, a locale
    // change, a keyboard. Reading the arguments each time would reopen a
    // dialog over the one already up, and closing it would leave a second
    // behind.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(arguments: const SettingsScreenArguments(openAiAssist: true)),
    );
    await tester.pumpAndSettle();

    // Anything that makes the screen's dependencies change: a new
    // MediaQuery is the cheapest.
    tester.view.physicalSize = const Size(1080, 2000);
    await tester.pumpAndSettle();

    expect(find.byType(AiAssistDialog), findsOneWidget);
  });

  testWidgets('the diary import opens from its tile (#1641)', (tester) async {
    locator.registerFactory(
      () => DiaryImportCubit(_FakeImportDiaryHistoryUsecase()),
    );
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    final tile = find.bySemanticsIdentifier('settings-diary-import');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byType(DiaryImportScreen), findsOneWidget);
  });

  testWidgets('opened from its own tile, the dialog closes back onto '
      'Settings (#1471)', (tester) async {
    // The other half of #1471: only a route pushed to host the dialog
    // closes with it. Someone who came to Settings and opened the row
    // themselves is still in Settings when they cancel.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    final tile = find.bySemanticsIdentifier('settings-ai-assist');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byType(AiAssistDialog), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('ai-assist-cancel'));
    await tester.pumpAndSettle();

    expect(find.byType(AiAssistDialog), findsNothing);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Trends chart order opens from its own tile (#531)', (
    tester,
  ) async {
    locator.registerSingleton<GetConfigUsecase>(_FakeGetConfigUsecase());
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    final tile = find.bySemanticsIdentifier('settings-trends-chart-order');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();

    expect(find.byType(TrendsChartOrderScreen), findsOneWidget);
  });

  testWidgets('Show AI Features off hides the AI meal assistance row and '
      'remembers it (#1518)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await locator.reset();
    final backing = _MemoryStorage();
    _register(storage: backing);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    final scrollable = find.byType(Scrollable).first;

    final aiRow = find.bySemanticsIdentifier('settings-ai-assist');
    await tester.scrollUntilVisible(aiRow, 200, scrollable: scrollable);
    expect(aiRow, findsOneWidget);

    final showAi = find.bySemanticsIdentifier('settings-show-ai');
    await tester.scrollUntilVisible(showAi, -200, scrollable: scrollable);
    await tester.ensureVisible(showAi);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SwitchListTile>(
            find.descendant(of: showAi, matching: find.byType(SwitchListTile)),
          )
          .value,
      isTrue,
    );
    await tester.tap(showAi);
    await tester.pumpAndSettle();

    expect(backing.store['AiAssistHiddenTag'], 'true');
    expect(
      tester
          .widget<SwitchListTile>(
            find.descendant(of: showAi, matching: find.byType(SwitchListTile)),
          )
          .value,
      isFalse,
    );
    // The row after it is on screen, and the row was between the two.
    final nextRow = find.bySemanticsIdentifier('settings-import-custom-food');
    await tester.scrollUntilVisible(nextRow, 200, scrollable: scrollable);
    await tester.ensureVisible(nextRow);
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('settings-health-sync'), findsOneWidget);
    expect(aiRow, findsNothing);
  });

  testWidgets('arguments that ask for nothing leave the screen alone', (
    tester,
  ) async {
    // Every other way into Settings pushes the route plain. A screen that
    // opened the AI dialog for them would be a worse bug than the one #852
    // fixes.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(arguments: const SettingsScreenArguments()));
    await tester.pumpAndSettle();

    expect(find.byType(AiAssistDialog), findsNothing);
  });

  testWidgets('the language list scrolls when it is taller than the dialog '
      '(#1331)', (tester) async {
    // Twelve rows do not fit on a short phone. The list used to be a bare
    // Column: it overflowed past the action buttons, the last language was
    // painted outside the dialog, and nothing scrolled to reach it.
    tester.view.physicalSize = const Size(750, 1334);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    final languageTile = find.text(l10nEn.settingsLanguageLabel);
    await tester.scrollUntilVisible(
      languageTile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    // `scrollUntilVisible` stops once the row's edge is on screen, which can
    // leave the point `tap` aims at, its centre, just below it.
    await tester.ensureVisible(languageTile);
    await tester.pumpAndSettle();
    await tester.tap(languageTile);
    await tester.pumpAndSettle();

    final dialogList = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(Scrollable),
    );
    expect(dialogList, findsOneWidget);

    // The picker lists the map in order, so its last entry is the last row.
    final lastLanguage = find.text(shippedLocales.values.last);
    await tester.scrollUntilVisible(lastLanguage, 100, scrollable: dialogList);
    await tester.tap(lastLanguage);
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
          .groupValue,
      shippedLocales.keys.last,
    );
    final actions = tester.getRect(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextButton),
          )
          .last,
    );
    expect(
      tester.getRect(lastLanguage).bottom,
      lessThanOrEqualTo(actions.top),
      reason: 'the row must sit above the buttons, not under them',
    );
  });

  testWidgets('toggling Show Meal Macros reloads the Diary, whose meal '
      'headers read the flag from DiaryBloc (#1359)', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    final tile = find.text(l10nEn.settingsShowMealMacros);
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();

    // Not before the flag is stored, or the Diary reads the old one back.
    final diaryBloc = locator<DiaryBloc>() as _FakeDiaryBloc;
    expect(diaryBloc.added, isEmpty);

    final settingsBloc = locator<SettingsBloc>() as _FakeSettingsBloc;
    settingsBloc.mealMacrosSaved!.complete();
    await tester.pumpAndSettle();

    expect(diaryBloc.added, contains(isA<LoadDiaryYearEvent>()));
  });

  testWidgets('Show calories and macros hides them once stored, and reloads '
      'Home, which writes the widget (#1312)', (tester) async {
    final visibility = EnergyMacrosVisibilityProvider(shown: true);
    addTearDown(visibility.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: visibility, child: _app()),
    );
    await tester.pumpAndSettle();

    final tile = find.text(l10nEn.settingsShowEnergyAndMacrosLabel);
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text(l10nEn.settingsShowEnergyAndMacrosSubtitle),
      findsOneWidget,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();

    // Not before it is stored, or Home writes the figures to the widget.
    final homeBloc = locator<HomeBloc>() as _FakeHomeBloc;
    final settingsBloc = locator<SettingsBloc>() as _FakeSettingsBloc;
    expect(settingsBloc.energyAndMacros, isFalse);
    expect(visibility.shown, isTrue);
    expect(homeBloc.added, isEmpty);

    settingsBloc.energyAndMacrosSaved!.complete();
    await tester.pumpAndSettle();

    expect(visibility.shown, isFalse);
    expect(homeBloc.added, contains(isA<LoadItemsEvent>()));
  });

  testWidgets('switching the custom trackers on reloads the Diary once it is '
      'stored (#1304)', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    final tile = find.text(l10nEn.customTrackersLabel);
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.manageCustomTrackersLabel), findsNothing);
    await tester.tap(tile);
    await tester.pumpAndSettle();

    final settingsBloc = locator<SettingsBloc>() as _FakeSettingsBloc;
    final diaryBloc = locator<DiaryBloc>() as _FakeDiaryBloc;
    expect(settingsBloc.savedCustomTrackers, [true]);
    expect(diaryBloc.added, isEmpty);

    settingsBloc.customTrackersSaved!.complete();
    await tester.pumpAndSettle();
    expect(diaryBloc.added, contains(isA<LoadDiaryYearEvent>()));
  });

  testWidgets('switched on, the custom trackers can be managed from the '
      'settings and switched off again', (tester) async {
    final settingsBloc = _FakeSettingsBloc(customTrackersEnabled: true);
    locator.unregister<SettingsBloc>();
    locator.registerSingleton<SettingsBloc>(settingsBloc);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text(l10nEn.manageCustomTrackersLabel),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text(l10nEn.customTrackersLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.customTrackersLabel));
    await tester.pump();

    expect(settingsBloc.savedCustomTrackers, [false]);
  });

  for (final wasOn in [false, true]) {
    testWidgets('Rest days for the streak go from $wasOn to ${!wasOn}, and '
        'Home and Trends reload once that is saved (#533)', (tester) async {
      final settingsBloc = _FakeSettingsBloc(streakRestDays: wasOn);
      locator.unregister<SettingsBloc>();
      locator.registerSingleton<SettingsBloc>(settingsBloc);
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      final title = find.text(l10nEn.settingsStreakRestDaysLabel);
      await tester.scrollUntilVisible(
        title,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(title);
      await tester.pumpAndSettle();
      final tile = find.bySemanticsIdentifier('settings-streak-rest-days');
      expect(tile, findsOneWidget);
      expect(
        tester
            .widget<SwitchListTile>(
              find.ancestor(of: title, matching: find.byType(SwitchListTile)),
            )
            .value,
        wasOn,
      );

      final homeBloc = locator<HomeBloc>() as _FakeHomeBloc;
      final trendsBloc = locator<TrendsBloc>() as _FakeTrendsBloc;
      homeBloc.added.clear();
      trendsBloc.added.clear();
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(settingsBloc.savedStreakRestDays, [!wasOn]);
      expect(homeBloc.added, isEmpty);
      expect(trendsBloc.added, isEmpty);

      settingsBloc.streakRestDaysSaved!.complete();
      await tester.pumpAndSettle();
      expect(homeBloc.added, contains(isA<LoadItemsEvent>()));
      expect(trendsBloc.added, contains(isA<RefreshTrendsEvent>()));
    });
  }

  testWidgets('Compact layout is off, and switches Home and the Diary once '
      'it is saved (#1758)', (tester) async {
    final layout = CompactLayoutProvider();
    addTearDown(layout.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: layout, child: _app()),
    );
    await tester.pumpAndSettle();

    final title = find.text(l10nEn.settingsCompactLayoutLabel);
    await tester.scrollUntilVisible(title, 200);
    await tester.ensureVisible(title);
    await tester.pumpAndSettle();
    final tile = find.ancestor(
      of: title,
      matching: find.byType(SwitchListTile),
    );
    bool isOn() => tester.widget<SwitchListTile>(tile).value;
    expect(isOn(), isFalse);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.identifier == 'settings-compact-layout',
      ),
      findsOneWidget,
    );

    final bloc = locator<SettingsBloc>() as _FakeSettingsBloc;
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(bloc.compactLayouts, [true]);
    expect(layout.isCompact, isFalse, reason: 'not stored yet');

    bloc.compactLayoutSaved!.complete();
    await tester.pumpAndSettle();
    expect(layout.isCompact, isTrue);
    expect(isOn(), isTrue);

    await tester.tap(title);
    bloc.compactLayoutSaved!.complete();
    await tester.pumpAndSettle();
    expect(bloc.compactLayouts, [true, false]);
    expect(layout.isCompact, isFalse);
    expect(isOn(), isFalse);
  });

  testWidgets('the per-meal targets switch is on by default, and turning it '
      'off reloads Home and the open Diary day once stored (#1642)', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    final tile = find.widgetWithText(
      SwitchListTile,
      l10nEn.settingsShowMealKcalTargetsLabel,
    );
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.identifier == 'settings-show-meal-kcal-targets',
      ),
      findsOneWidget,
    );

    final homeBloc = locator<HomeBloc>() as _FakeHomeBloc;
    final dayBloc = locator<CalendarDayBloc>() as _FakeCalendarDayBloc;
    homeBloc.added.clear();
    dayBloc.added.clear();
    await tester.tap(tile);
    await tester.pumpAndSettle();

    // Not before the flag is stored, or both read the old one back.
    final settingsBloc = locator<SettingsBloc>() as _FakeSettingsBloc;
    expect(settingsBloc.mealTargetsValue, isFalse);
    expect(homeBloc.added, isEmpty);
    expect(dayBloc.added, isEmpty);

    settingsBloc.mealTargetsSaved!.complete();
    await tester.pumpAndSettle();

    expect(homeBloc.added, contains(isA<LoadItemsEvent>()));
    expect(dayBloc.added, contains(isA<RefreshCalendarDayEvent>()));
  });

  testWidgets('Support OpenNutriTracker is the first About row, with a '
      'chevron, and opens the Support page (#1536)', (tester) async {
    final store = FakeTipStore();
    addTearDown(store.dispose);
    locator.registerSingleton<TipJarCubit>(TipJarCubit(store, FakeTipConfig()));
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    final support = find.text(l10nEn.settingsSupportLabel);
    await tester.scrollUntilVisible(support, 300);
    await tester.pumpAndSettle();

    // In the About card, above what used to be its first row.
    final group = find.ancestor(
      of: support,
      matching: find.byType(SettingsGroup),
    );
    for (final row in [
      l10nEn.settingsPrivacySettings,
      l10nEn.settingsReportErrorLabel,
      l10nEn.settingAboutLabel,
    ]) {
      expect(
        find.descendant(of: group, matching: find.text(row)),
        findsOneWidget,
      );
    }
    expect(
      tester.getTopLeft(support).dy,
      lessThan(tester.getTopLeft(find.text(l10nEn.settingsPrivacySettings)).dy),
    );
    expect(find.text(l10nEn.settingsSupportSubtitle), findsOneWidget);

    Finder chevronIn(Finder title) => find.descendant(
      of: find.ancestor(of: title, matching: find.byType(ListTile)),
      matching: find.byIcon(Icons.chevron_right_rounded),
    );
    expect(chevronIn(support), findsOneWidget);
    // The rest of About is unchanged: no chevrons there.
    expect(chevronIn(find.text(l10nEn.settingsReportErrorLabel)), findsNothing);

    await tester.tap(support);
    await tester.pumpAndSettle();

    expect(find.byType(SupportScreen), findsOneWidget);
  });

  group('Delete all my data', () {
    late _FakeDeleteAllUserDataUsecase wipe;
    late _FakeHiveDBProvider provider;
    final navigatorKey = GlobalKey<NavigatorState>();
    final message = l10nEn.healthSyncEntriesRemainLabel(healthPlatformName);

    Future<void> startWiping(WidgetTester tester) async {
      wipe = _FakeDeleteAllUserDataUsecase();
      provider = _FakeHiveDBProvider();
      locator.registerSingleton<DeleteAllUserDataUsecase>(wipe);
      locator.registerSingleton<HiveDBProvider>(provider);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          home: const SettingsScreen(),
          routes: {
            NavigationOptions.onboardingRoute: (_) =>
                const Scaffold(body: Text('onboarding')),
          },
        ),
      );
      await tester.pumpAndSettle();
      final tile = find.bySemanticsIdentifier('settings-delete-all-data');
      await tester.scrollUntilVisible(
        tile,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.settingsDeleteAllDataConfirmAction));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    for (final cleared in [false, true]) {
      testWidgets(
        cleared
            ? 'ends on onboarding, with nothing to say'
            : 'ends on onboarding, saying what the health store may still hold',
        (tester) async {
          await startWiping(tester);
          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          wipe.wiped.complete(cleared);
          await tester.pumpAndSettle();
          expect(find.text('onboarding'), findsOneWidget);
          expect(find.text(message), cleared ? findsNothing : findsOneWidget);
        },
      );
    }

    testWidgets('ends on onboarding even if Settings is gone by then', (
      tester,
    ) async {
      await startWiping(tester);
      unawaited(
        navigatorKey.currentState!.pushAndRemoveUntil(
          MaterialPageRoute<void>(builder: (_) => const Scaffold()),
          (_) => false,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SettingsScreen), findsNothing);

      wipe.wiped.complete(false);
      await tester.pumpAndSettle();
      expect(find.text('onboarding'), findsOneWidget);
      expect(find.text(message), findsOneWidget);
    });

    testWidgets('does not send a profile switched to meanwhile to '
        'onboarding', (tester) async {
      await startWiping(tester);
      provider.activeProfileId = 'b';

      wipe.wiped.complete(false);
      await tester.pumpAndSettle();
      expect(find.text('onboarding'), findsNothing);
      expect(find.text(message), findsOneWidget);
    });
  });
}
