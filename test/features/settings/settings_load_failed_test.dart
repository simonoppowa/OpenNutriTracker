import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/set_day_boundary_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/styles/accent_colors.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/probe_ai_endpoint_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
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

// When the settings could not be read, the screen, its copy in the You tab
// and the accent colour page kept their progress circle for good. The real
// bloc and pages run here over a source that fails on demand.

class _Config extends Fake implements GetConfigUsecase {
  /// What each load waits for, in order; a load past the end starts at once.
  final gates = <Completer<void>>[];
  bool fails = false;
  int loads = 0;

  /// Tells one load, or one profile, from the next on screen.
  Color accent = _first;

  @override
  Future<ConfigEntity> getConfig() async {
    final gate = loads < gates.length ? gates[loads] : null;
    loads++;
    // The values are those of when the load began.
    final shown = accent;
    await gate?.future;
    if (fails) throw StateError('box closed');
    return ConfigEntity(
      true,
      true,
      false,
      AppThemeEntity.system,
      useMaterialYou: false,
      accentColor: shown.toARGB32(),
    );
  }
}

final _first = accentPresetColors[2];
final _other = accentPresetColors[5];

class _Cache extends Fake implements RemoteSearchCacheDataSource {
  bool fails = false;

  @override
  int get count => 0;

  @override
  Future<int> getStorageSizeBytes() async =>
      fails ? throw StateError('box closed') : 0;
}

class _AddConfig extends Fake implements AddConfigUsecase {}

class _AddTrackedDay extends Fake implements AddTrackedDayUsecase {}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {}

class _GetTrackedDay extends Fake implements GetTrackedDayUsecase {}

class _SetDayBoundary extends Fake implements SetDayBoundaryUsecase {}

class _FakeProfileBloc extends Fake implements ProfileBloc {}

class _FakeHomeBloc extends Fake implements HomeBloc {}

class _FakeDiaryBloc extends Fake implements DiaryBloc {}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {}

class _FakeTrendsBloc extends Fake implements TrendsBloc {}

class _FakeProber extends Fake implements AiEndpointProber {}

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

/// One of the three places that show the settings.
typedef _Place = ({
  String name,
  String retry,
  Widget Function(Key? key) page,

  /// The accent colour the page shows as the current one.
  Color? Function(WidgetTester tester) shownAccent,
});

Color? _accentRowColor(WidgetTester tester) {
  final row = find.bySemanticsIdentifier('settings-accent-colour');
  if (row.evaluate().isEmpty) return null;
  for (final box in tester.widgetList<Container>(
    find.descendant(of: row, matching: find.byType(Container)),
  )) {
    final decoration = box.decoration;
    if (decoration is BoxDecoration &&
        accentPresetColors.contains(decoration.color)) {
      return decoration.color;
    }
  }
  return null;
}

Color? _pickedSwatchColor(WidgetTester tester) {
  final tick = find.byIcon(Icons.check_rounded);
  if (tick.evaluate().isEmpty) return null;
  final box = tester.widget<Container>(
    find.ancestor(of: tick, matching: find.byType(Container)).first,
  );
  return (box.decoration! as BoxDecoration).color;
}

final _places = <_Place>[
  (
    name: 'the settings screen',
    retry: 'settings-retry',
    page: (key) => SettingsScreen(key: key),
    shownAccent: _accentRowColor,
  ),
  (
    name: 'the settings in the You tab',
    retry: 'settings-retry',
    // As the You tab hosts it.
    page: (key) => Scaffold(
      key: key,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 60),
        children: const [
          Card(
            margin: EdgeInsets.zero,
            child: ExpansionTile(
              title: Text('Settings'),
              initiallyExpanded: true,
              children: [SettingsScreen(embedded: true)],
            ),
          ),
        ],
      ),
    ),
    shownAccent: _accentRowColor,
  ),
  (
    name: 'the accent colour page',
    retry: 'accent-retry',
    page: (key) => AccentColourScreen(key: key),
    shownAccent: _pickedSwatchColor,
  ),
];

void main() {
  late _Config config;
  late _Cache cache;
  late List<LogRecord> errors;

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'OpenNutriTracker',
      packageName: 'test',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    config = _Config();
    cache = _Cache();
    errors = [];
    final subscription = Logger.root.onRecord
        .where((record) => record.error != null)
        .listen(errors.add);
    addTearDown(subscription.cancel);
    final credentials = AiCredentialStorage(_EmptyStorage());
    locator
      // Lazy, so it is created inside the test's fake clock.
      ..registerLazySingleton<SettingsBloc>(
        () => SettingsBloc(
          config,
          _AddConfig(),
          _AddTrackedDay(),
          _KcalGoal(),
          _MacroGoal(),
          cache,
          _GetTrackedDay(),
          _SetDayBoundary(),
        ),
      )
      ..registerSingleton<ProfileBloc>(_FakeProfileBloc())
      ..registerSingleton<HomeBloc>(_FakeHomeBloc())
      ..registerSingleton<DiaryBloc>(_FakeDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<TrendsBloc>(_FakeTrendsBloc())
      ..registerSingleton<DailyTotalsService>(FakeDailyTotalsService())
      ..registerSingleton<AiCredentialStorage>(credentials)
      ..registerSingleton<AiEndpointProbeRunner>(
        AiEndpointProbeRunner(credentials, _FakeProber()),
      );
  });

  tearDown(() async => locator.reset());

  // Not pumpAndSettle: it never returns while a progress circle turns.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpPage(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(400, 4000),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ThemeModeProvider(appTheme: AppThemeEntity.system),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: page,
        ),
      ),
    );
    await settle(tester);
  }

  /// What every changed setting sends.
  Future<void> reload(WidgetTester tester) async {
    locator<SettingsBloc>().add(LoadSettingsEvent());
    await settle(tester);
  }

  final spinner = find.byType(CircularProgressIndicator);

  for (final place in _places) {
    group(place.name, () {
      Finder retry() => find.bySemanticsIdentifier(place.retry);

      void expectError(WidgetTester tester) {
        expect(find.byType(ErrorDialog), findsOneWidget);
        expect(find.text('Error while loading data'), findsOneWidget);
        expect(find.textContaining('box closed'), findsNothing);
        expect(retry(), findsOneWidget);
        expect(spinner, findsNothing);
        expect(place.shownAccent(tester), isNull);
      }

      void expectAccent(WidgetTester tester, Color accent) {
        expect(find.byType(ErrorDialog), findsNothing);
        expect(spinner, findsNothing);
        expect(place.shownAccent(tester), accent);
      }

      testWidgets('a failing first load shows the error and logs it once', (
        tester,
      ) async {
        config.fails = true;
        await pumpPage(tester, place.page(null));
        expectError(tester);
        expect(errors.single.error, isA<StateError>());
        expect(errors.single.stackTrace, isNotNull);
      });

      testWidgets('so does a failure after the settings were read', (
        tester,
      ) async {
        cache.fails = true;
        await pumpPage(tester, place.page(null));
        expectError(tester);
        expect(errors, hasLength(1));
      });

      testWidgets('Retry shows progress, then the settings', (tester) async {
        config
          ..fails = true
          ..gates.addAll([Completer()..complete(), Completer()]);
        await pumpPage(tester, place.page(null));

        config.fails = false;
        await tester.tap(retry());
        await settle(tester);
        expect(spinner, findsOneWidget);
        expect(find.byType(ErrorDialog), findsNothing);

        config.gates.last.complete();
        await settle(tester);
        expectAccent(tester, _first);
      });

      testWidgets('a Retry that fails again shows the error again, and the '
          'next one still works', (tester) async {
        config.fails = true;
        await pumpPage(tester, place.page(null));

        await tester.tap(retry());
        await settle(tester);
        expect(config.loads, 2);
        expect(errors, hasLength(2));
        expectError(tester);

        config.fails = false;
        await tester.tap(retry());
        await settle(tester);
        expectAccent(tester, _first);
      });

      testWidgets('a failing refresh replaces the old settings, and the next '
          'reload brings the page back by itself', (tester) async {
        await pumpPage(tester, place.page(null));
        expectAccent(tester, _first);

        config.fails = true;
        await reload(tester);
        expectError(tester);

        config
          ..fails = false
          ..accent = _other;
        await reload(tester);
        expectAccent(tester, _other);
      });

      for (final fails in [false, true]) {
        testWidgets('an old load that ${fails ? 'fails' : 'succeeds'} late '
            'does not replace the newer settings', (tester) async {
          config.gates.add(Completer());
          await pumpPage(tester, place.page(null));
          config.accent = _other;
          await reload(tester);
          expectAccent(tester, _other);

          config.fails = fails;
          config.gates.single.complete();
          await settle(tester);
          expectAccent(tester, _other);
          expect(errors, hasLength(fails ? 1 : 0));
        });
      }

      testWidgets('an old load that succeeds late does not hide a newer '
          'error', (tester) async {
        config.gates.addAll([Completer(), Completer()]);
        await pumpPage(tester, place.page(null));
        await reload(tester);

        config.fails = true;
        config.gates[1].complete();
        await settle(tester);
        expectError(tester);

        config.fails = false;
        config.gates[0].complete();
        await settle(tester);
        expectError(tester);
      });

      testWidgets('after a profile switch a failed load shows nothing of the '
          'previous profile, not even from a slow load', (tester) async {
        await pumpPage(tester, place.page(const ValueKey('first')));
        expectAccent(tester, _first);
        // Still reading the first profile when the switch comes.
        config.gates.addAll([Completer()..complete(), Completer()]);
        locator<SettingsBloc>().add(LoadSettingsEvent());
        await settle(tester);

        // The switch reloads the bloc, which stays, and replaces the page.
        config
          ..fails = true
          ..accent = _other;
        locator<SettingsBloc>().add(LoadSettingsEvent());
        await pumpPage(tester, place.page(const ValueKey('second')));
        expectError(tester);

        config.fails = false;
        config.gates.last.complete();
        await settle(tester);
        expectError(tester);

        await tester.tap(retry());
        await settle(tester);
        expectAccent(tester, _other);
      });

      testWidgets('at 320 px and the largest text Retry stays in reach', (
        tester,
      ) async {
        config
          ..fails = true
          ..gates.addAll([Completer()..complete(), Completer()]);
        await pumpPage(
          tester,
          place.page(null),
          size: const Size(320, 480),
          textScale: 3.2,
        );
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(retry());
        await settle(tester);
        final button = tester.getRect(retry());
        expect(button.left, greaterThanOrEqualTo(0));
        expect(button.right, lessThanOrEqualTo(320));
        // Only that it reloads: the loaded rows are not what is tested here.
        await tester.tap(retry());
        await settle(tester);
        expect(config.loads, 2);
        expect(spinner, findsOneWidget);
      });
    });
  }
}
