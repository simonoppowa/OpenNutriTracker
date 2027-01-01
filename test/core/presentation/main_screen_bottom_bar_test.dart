import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/presentation/main_screen.dart';
import 'package:opennutritracker/core/presentation/widgets/add_item_bottom_sheet.dart';
import 'package:opennutritracker/core/presentation/widgets/glass_bottom_bar.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/liquid_glass_support.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/profile_page.dart';
import 'package:opennutritracker/features/quick_snack/presentation/widgets/quick_snack_panel.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/test_l10n.dart';

// #1675: on iOS 26 and later the main screen has a floating glass bar. Android
// and older iOS keep the Material bar with its notched, centre-docked button.

class _IdleHomeBloc extends Cubit<HomeState> implements HomeBloc {
  _IdleHomeBloc() : super(HomeLoadingState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleDiaryBloc extends Cubit<DiaryState> implements DiaryBloc {
  _IdleDiaryBloc() : super(DiaryLoadingState());

  @override
  DateTime currentDay = DateTime.now();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleProfileBloc extends Cubit<ProfileState> implements ProfileBloc {
  _IdleProfileBloc() : super(ProfileLoadingState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  CalendarDayState get state => CalendarDayInitial();

  @override
  void add(CalendarDayEvent event) {}
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

class _NoWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future.value(0);
}

class _FakeConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _FakeUser extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _NoTrackedDays extends Fake implements GetTrackedDayUsecase {
  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async => [];
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getAllEntries() async => [];
}

class _NoWeight extends Fake implements GetWeightLogUsecase {
  @override
  Future<List<WeightLogEntity>> getAllEntries() async => [];
}

class _NoIntakes extends Fake implements GetIntakeUsecase {
  @override
  Future<List<IntakeEntity>> getRecentIntake() async => [];
}

const _tabs = {
  'nav-home': HomePage,
  'nav-diary': DiaryPage,
  'nav-trends': TrendsPage,
  'nav-you': ProfilePage,
};

void main() {
  setUp(() {
    locator
      ..registerSingleton<GetConfigUsecase>(_FakeConfig())
      ..registerSingleton<GetIntakeUsecase>(_NoIntakes())
      ..registerSingleton<HomeBloc>(_IdleHomeBloc())
      ..registerSingleton<DiaryBloc>(_IdleDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerSingleton<ActivityDetailBloc>(_FakeActivityDetailBloc())
      ..registerSingleton<ImportWorkoutsUsecase>(_NoWorkouts())
      ..registerSingleton<ProfileBloc>(_IdleProfileBloc())
      // Lazy, so it is created inside the test's fake clock.
      ..registerLazySingleton<TrendsBloc>(
        () => TrendsBloc(
          _NoTrackedDays(),
          _NoWeight(),
          _FakeUser(),
          _FakeConfig(),
          _NoWater(),
        ),
      );
  });

  tearDown(() async {
    LiquidGlassSupport.debugIosMajorVersion = null;
    await locator.reset();
  });

  // The idle tabs show a spinner that never ends, so nothing can settle.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// An iPhone 17 unless told otherwise, with its status bar and home
  /// indicator.
  Future<void> pumpMainScreen(
    WidgetTester tester, {
    Size size = const Size(402, 874),
    double textScale = 1,
    Locale locale = const Locale('en'),
    Brightness brightness = Brightness.light,
    MediaQueryData Function(MediaQueryData)? media,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size
      ..padding = const FakeViewPadding(top: 62, bottom: 34)
      ..viewPadding = const FakeViewPadding(top: 62, bottom: 34);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: MaterialApp(
          theme: buildAppTheme(
            brightness == Brightness.light ? AppPalette.light : AppPalette.dark,
          ),
          locale: locale,
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          builder: (context, child) {
            final data = MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale));
            return MediaQuery(data: media?.call(data) ?? data, child: child!);
          },
          home: const MainScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  Finder id(String identifier) => find.bySemanticsIdentifier(identifier);

  Scaffold scaffold(WidgetTester tester) => tester.widget<Scaffold>(
    find
        .descendant(
          of: find.byType(MainScreen),
          matching: find.byType(Scaffold),
        )
        .first,
  );

  group('without glass, on Android and iOS before 26', () {
    // Null is this test host, which is no iOS at all, as Android is none.
    for (final version in [null, 18, 25]) {
      final platform = version == null ? 'no iOS' : 'iOS $version';

      testWidgets('$platform keeps the Material bar and docked button', (
        tester,
      ) async {
        LiquidGlassSupport.debugIosMajorVersion = version;
        await pumpMainScreen(tester);

        expect(find.byType(GlassBottomBar), findsNothing);
        expect(find.byType(GlassTabBar), findsNothing);
        expect(find.byType(GlassButton), findsNothing);

        final screen = scaffold(tester);
        expect(screen.extendBody, isFalse);
        expect(
          screen.floatingActionButtonLocation,
          FloatingActionButtonLocation.centerDocked,
        );
        final bar = tester.widget<BottomAppBar>(find.byType(BottomAppBar));
        expect(bar.color, AppPalette.light.surface);
        expect(bar.surfaceTintColor, Colors.transparent);
        expect(bar.elevation, 0);
        expect(bar.height, 78);
        expect(bar.padding, EdgeInsets.zero);
        expect(bar.shape, isA<CircularNotchedRectangle>());
        expect(bar.notchMargin, 8);

        // Two tabs, the 64 wide gap under the button, two tabs.
        const tabWidth = (402 - 64) / 4;
        for (final (identifier, left) in [
          ('nav-home', 0.0),
          ('nav-diary', tabWidth),
          ('nav-trends', 2 * tabWidth + 64),
          ('nav-you', 3 * tabWidth + 64),
        ]) {
          final item = tester.getRect(
            find.ancestor(
              of: find.byIcon(switch (identifier) {
                'nav-home' => Icons.home_rounded,
                'nav-diary' => Icons.book_outlined,
                'nav-trends' => Icons.insights_outlined,
                _ => Icons.account_circle_outlined,
              }),
              matching: find.byType(InkWell),
            ),
          );
          expect(item.left, closeTo(left, 0.01), reason: identifier);
          expect(item.width, closeTo(tabWidth, 0.01), reason: identifier);
        }

        final fab = tester.getRect(find.byType(FloatingActionButton));
        expect(fab.size, const Size(56, 56));
        expect(fab.center.dx, 201);
        // Half of it stands above the bar, which adds the home indicator.
        expect(fab.center.dy, 874 - 78 - 34);
      });
    }

    testWidgets('the pages end above the bar and get no extra room', (
      tester,
    ) async {
      await pumpMainScreen(tester);

      final page = find.byType(HomePage);
      expect(MediaQuery.paddingOf(tester.element(page)).bottom, 0);
      expect(
        tester.getRect(page).bottom,
        tester.getRect(find.byType(BottomAppBar)).top,
      );
    });
  });

  for (final version in [null, 26]) {
    group(version == null ? 'Material bar' : 'glass bar', () {
      setUp(() => LiquidGlassSupport.debugIosMajorVersion = version);

      testWidgets('each tab opens its page and reports itself selected', (
        tester,
      ) async {
        await pumpMainScreen(tester);

        for (final MapEntry(key: identifier, value: page) in _tabs.entries) {
          // The glass bar takes the tap itself, above the tab.
          await tester.tap(id(identifier), warnIfMissed: false);
          await settle(tester);
          expect(find.byType(page), findsOneWidget, reason: identifier);
          for (final other in _tabs.values) {
            expect(
              find.byType(other),
              other == page ? findsOneWidget : findsNothing,
              reason: '$identifier shows only its own page',
            );
          }
        }
      });

      testWidgets('the add button opens the Add sheet', (tester) async {
        await pumpMainScreen(tester);

        await tester.tap(id('fab-add-item'));
        await settle(tester);
        expect(find.byType(AddItemBottomSheet), findsOneWidget);
        expect(find.byType(QuickSnackPanel), findsNothing);
      });

      testWidgets('a long press on the add button opens the quick snack', (
        tester,
      ) async {
        await pumpMainScreen(tester);

        await tester.longPress(id('fab-add-item'));
        await settle(tester);
        expect(find.byType(QuickSnackPanel), findsOneWidget);
        expect(find.byType(AddItemBottomSheet), findsNothing);
        expect(
          tester.getRect(find.byType(QuickSnackPanel)).bottom,
          lessThan(tester.getRect(id('fab-add-item')).top),
        );
      });

      testWidgets('a screen reader gets the quick snack on the add button', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await pumpMainScreen(tester);

        expect(
          tester
              .getSemantics(id('fab-add-item'))
              .getSemanticsData()
              .customSemanticsActionIds,
          contains(
            CustomSemanticsAction.getIdentifier(
              CustomSemanticsAction(label: l10nEn.quickSnackTitle),
            ),
          ),
        );
        handle.dispose();
      });
    });
  }

  group('glass bar', () {
    setUp(() => LiquidGlassSupport.debugIosMajorVersion = 26);

    testWidgets('replaces the Material bar and its button', (tester) async {
      await pumpMainScreen(tester);

      expect(find.byType(GlassBottomBar), findsOneWidget);
      expect(find.byType(BottomAppBar), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('a screen reader finds label, role, state and action on the '
        'node with the identifier', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpMainScreen(tester);

      for (final (identifier, label) in [
        ('nav-home', 'Home'),
        ('nav-diary', 'Diary'),
        ('nav-trends', 'Trends'),
        ('nav-you', 'You'),
        ('fab-add-item', 'Add'),
      ]) {
        final data = tester.getSemantics(id(identifier)).getSemanticsData();
        expect(data.label, label);
        expect(data.flagsCollection.isButton, isTrue, reason: identifier);
        expect(data.hasAction(SemanticsAction.tap), isTrue, reason: identifier);
        if (identifier != 'fab-add-item') {
          expect(
            data.flagsCollection.isSelected,
            identifier == 'nav-home' ? Tristate.isTrue : Tristate.isFalse,
            reason: identifier,
          );
        }
      }

      tester.semantics.tap(
        find.semantics.byPredicate((node) => node.identifier == 'nav-you'),
      );
      await settle(tester);
      expect(find.byType(ProfilePage), findsOneWidget);
      handle.dispose();
    });

    testWidgets('floats over the page, which learns how much it covers', (
      tester,
    ) async {
      await pumpMainScreen(tester);

      final page = find.byType(HomePage);
      final bar = tester.getRect(find.byType(GlassBottomBar));
      expect(bar.bottom, 874);
      expect(tester.getRect(page).bottom, 874);
      expect(MediaQuery.paddingOf(tester.element(page)).bottom, bar.height);
    });

    testWidgets('the end of a page scrolls clear of it', (tester) async {
      await pumpMainScreen(tester);
      await tester.tap(id('nav-trends'));
      await settle(tester);

      final list = find.descendant(
        of: find.byType(TrendsPage),
        matching: find.byType(ListView),
      );
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position;
      position.jumpTo(position.maxScrollExtent);
      await settle(tester);

      final lastText = tester.getRect(
        find.descendant(of: list, matching: find.byType(Text)).last,
      );
      expect(
        lastText.bottom,
        lessThan(tester.getRect(find.byType(GlassTabBar)).top),
      );
    });

    testWidgets('a snack bar sits above it', (tester) async {
      await pumpMainScreen(tester);

      ScaffoldMessenger.of(
        tester.element(find.byType(HomePage)),
      ).showSnackBar(const SnackBar(content: Text('Saved')));
      await settle(tester);

      expect(
        tester.getRect(find.byType(SnackBar)).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(GlassTabBar)).top),
      );
    });

    testWidgets('stays behind the keyboard, which the page ends above', (
      tester,
    ) async {
      await pumpMainScreen(tester);
      tester.view
        ..viewInsets = const FakeViewPadding(bottom: 336)
        ..padding = const FakeViewPadding(top: 62);
      await settle(tester);

      expect(tester.getRect(find.byType(GlassBottomBar)).bottom, 874);
      expect(tester.getRect(find.byType(HomePage)).bottom, 874 - 336);
    });

    testWidgets('stays narrow and centred in landscape', (tester) async {
      await pumpMainScreen(tester, size: const Size(874, 402));

      final tabs = tester.getRect(find.byType(GlassTabBar));
      final add = tester.getRect(find.byType(GlassButton));
      expect(add.right - tabs.left, 480);
      expect((add.right + tabs.left) / 2, 437);
    });

    for (final (locale, scale, size) in [
      ('de', 1.0, const Size(402, 874)),
      ('de', 3.12, const Size(402, 874)),
      // The longest shipped label, on the narrowest iPhone with iOS 26.
      ('pl', 3.12, const Size(375, 667)),
      ('en', 3.12, const Size(320, 568)),
    ]) {
      testWidgets('$locale labels fit their tabs at text scale $scale on a '
          '${size.width.round()} wide screen', (tester) async {
        await pumpMainScreen(
          tester,
          locale: Locale(locale),
          textScale: scale,
          size: size,
        );
        expect(tester.takeException(), isNull);

        final strings = lookupS(Locale(locale));
        final bar = find.byType(GlassTabBar);
        final tabWidth = (tester.getSize(bar).width - 8) / 4;
        for (final label in [
          strings.homeLabel,
          strings.diaryLabel,
          strings.trendsLabel,
          strings.youLabel,
        ]) {
          final text = find
              .descendant(of: bar, matching: find.text(label))
              .first;
          expect(
            tester.getSize(text).width,
            lessThanOrEqualTo(tabWidth + 0.01),
            reason: label,
          );
        }
        // No tab was shrunk as a whole: every icon has the same size.
        final icons = find.descendant(of: bar, matching: find.byType(Icon));
        final heights = {
          for (final icon in icons.evaluate())
            tester.getRect(find.byWidget(icon.widget).first).height.round(),
        };
        expect(heights, hasLength(1));
      });
    }

    testWidgets('follows the app theme when the system has the other one', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await pumpMainScreen(tester, brightness: Brightness.dark);

      expect(
        GlassTheme.brightnessOf(tester.element(find.byType(GlassTabBar))),
        Brightness.dark,
      );
    });

    testWidgets('Increase Contrast brings back the solid Material bar', (
      tester,
    ) async {
      await pumpMainScreen(
        tester,
        media: (data) => data.copyWith(highContrast: true),
      );

      expect(find.byType(GlassBottomBar), findsNothing);
      expect(find.byType(BottomAppBar), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(
        MediaQuery.paddingOf(tester.element(find.byType(HomePage))).bottom,
        0,
      );
    });

    testWidgets('Reduce Motion reaches the glass', (tester) async {
      await pumpMainScreen(
        tester,
        media: (data) => data.copyWith(disableAnimations: true),
      );

      final accessibility = GlassAccessibilityData.of(
        tester.element(find.byType(GlassTabBar)),
      );
      expect(accessibility.reduceMotion, isTrue);

      await tester.tap(id('nav-diary'));
      await settle(tester);
      expect(find.byType(DiaryPage), findsOneWidget);
    });
  });
}
