import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_all_user_data_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/probe_ai_endpoint_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/tip_jar_cubit.dart';
import 'package:opennutritracker/features/settings/presentation/support/support_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_sync_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/settings_rows.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/ai_assist_dialog.dart';
import 'package:opennutritracker/features/settings/settings_screen.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../helpers/fake_tip_store.dart';
import '../../helpers/test_l10n.dart';

/// A loaded settings screen without the config box behind it.
///
/// The screen only ever reads the state and posts `LoadSettingsEvent`, so a
/// bloc that answers with one fixed loaded state renders exactly what the
/// real one renders — and skips Hive, `package_info`, and the cache size
/// read, none of which are what these tests are about.
class _FakeSettingsBloc extends Fake implements SettingsBloc {
  @override
  SettingsState get state =>
      const SettingsLoadedState('1.0.0', false, AppThemeEntity.system, false);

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
}

/// The screen resolves these in `initState` and only calls them from
/// controls no test here touches.
class _FakeProfileBloc extends Fake implements ProfileBloc {}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  final List<DiaryEvent> added = [];

  @override
  void add(DiaryEvent event) => added.add(event);
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

class _FakeTrendsBloc extends Fake implements TrendsBloc {
  @override
  void add(TrendsEvent event) {}
}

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

    final lastLanguage = find.text('Español');
    await tester.scrollUntilVisible(lastLanguage, 100, scrollable: dialogList);
    await tester.tap(lastLanguage);
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
          .groupValue,
      'es',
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
