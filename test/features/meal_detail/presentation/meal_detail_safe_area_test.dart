import 'dart:math' as math;

import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/daily_kcal_overview.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_title_expanded.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/day_screens.dart';
import '../../../helpers/fake_favourites.dart';

/// The meal detail screen paints its canvas colour behind the status bar and
/// the home indicator.
///
/// A `SafeArea` around the whole `Scaffold` shrank the page to the safe
/// rectangle, so nothing painted the insets and they showed as black bars on
/// iPhones. The page now fills the screen; the pinned app bar keeps its
/// content below the status bar and the bottom sheet keeps Add above the
/// home indicator.
void main() {
  final getIt = GetIt.instance;
  late _FakeGetTrackedDayUsecase getTrackedDay;

  // A large iPhone with a Dynamic Island: 430 x 932 points, 59 pt status
  // bar, 34 pt home indicator. (The test font's wide glyphs overflow the
  // macro row on narrower screens.)
  const screen = Size(430, 932);
  const topInset = 59.0;
  const bottomInset = 34.0;
  const keyboardHeight = 300.0;
  const devicePixelRatio = 3.0;

  setUpAll(loadAppFont);

  setUp(() {
    getTrackedDay = _FakeGetTrackedDayUsecase();
    getIt.registerLazySingleton<MealDetailBloc>(
      () => MealDetailBloc(
        _FakeAddIntakeUsecase(),
        _FakeAddTrackedDayUsecase(),
        _FakeGetKcalGoalUsecase(),
        _FakeGetMacroGoalUsecase(),
        getTrackedDay,
        _FakeProductsRepository(),
        _FakeRemoteSearchCacheDataSource(),
      ),
    );
    getIt.registerLazySingleton<GetConfigUsecase>(_FakeGetConfigUsecase.new);
    getIt.registerLazySingleton<GetIntakeUsecase>(_FakeGetIntakeUsecase.new);
    getIt.registerLazySingleton<CacheManager>(_FakeCacheManager.new);
    final favourites = FakeFavourites();
    getIt.registerFactory<FavouriteToggleBloc>(
      () => FavouriteToggleBloc(favourites.get, favourites.toggle),
    );
    getIt.registerLazySingleton<HomeBloc>(_FakeHomeBloc.new);
    getIt.registerLazySingleton<DiaryBloc>(_FakeDiaryBloc.new);
    getIt.registerLazySingleton<CalendarDayBloc>(_FakeCalendarDayBloc.new);
  });

  tearDown(() async {
    await getIt.reset();
  });

  const meal = MealEntity(
    code: 'safe-area-test',
    name: 'Oats',
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: 'g',
    servingSize: null,
    nutriments: MealNutrimentsEntity(
      energyKcal100: 370,
      carbohydrates100: 60,
      fat100: 7,
      proteins100: 13,
      sugars100: 1,
      saturatedFat100: 1,
      fiber100: 10,
    ),
    source: MealSourceEntity.custom,
  );

  Future<void> pumpMealDetail(
    WidgetTester tester,
    Brightness brightness, {
    MealEntity shown = meal,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = screen * devicePixelRatio;
    tester.view.devicePixelRatio = devicePixelRatio;
    tester.view.padding = const FakeViewPadding(
      top: topInset * devicePixelRatio,
      bottom: bottomInset * devicePixelRatio,
    );
    tester.view.viewPadding = const FakeViewPadding(
      top: topInset * devicePixelRatio,
      bottom: bottomInset * devicePixelRatio,
    );
    addTearDown(tester.view.reset);

    Route<void> routeFor(RouteSettings settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => const MealDetailScreen(),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          theme: theme ?? ThemeData(brightness: brightness),
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          initialRoute: NavigationOptions.mealDetailRoute,
          onGenerateInitialRoutes: (_) => [
            routeFor(
              RouteSettings(
                name: NavigationOptions.mealDetailRoute,
                arguments: MealDetailScreenArguments(
                  shown,
                  IntakeTypeEntity.breakfast,
                  DateTime(2026, 10, 25),
                  false,
                ),
              ),
            ),
          ],
          onGenerateRoute: routeFor,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the day total does not cover the name', (tester) async {
    getTrackedDay.tracked = TrackedDayEntity(
      day: DateTime(2026, 10, 25),
      calorieGoal: 2500,
      caloriesTracked: 0,
    );
    await pumpMealDetail(
      tester,
      Brightness.light,
      shown: MealEntity(
        code: meal.code,
        name: 'Greek yogurt',
        url: null,
        mealQuantity: null,
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: 'g',
        servingSize: null,
        nutriments: meal.nutriments,
        source: MealSourceEntity.custom,
      ),
      theme: buildAppTheme(AppPalette.light),
    );

    final nameRect = tester.getRect(
      find.descendant(
        of: find.byType(MealTitleExpanded),
        matching: find.byType(AutoSizeText),
      ),
    );
    final overviewRect = tester.getRect(find.byType(DailyKcalOverview));
    expect(nameRect.bottom, lessThanOrEqualTo(overviewRect.top));
  });

  testWidgets('a moving keyboard does not reload the day totals', (
    tester,
  ) async {
    await pumpMealDetail(tester, Brightness.light);
    final readsBefore = getTrackedDay.reads;
    expect(readsBefore, greaterThan(0));

    // The insets change on every frame of the keyboard animation. If the
    // screen's State depends on them, didChangeDependencies runs each time
    // and reads the day from the database again.
    for (var frame = 1; frame <= 10; frame++) {
      tester.view.viewInsets = FakeViewPadding(
        bottom: keyboardHeight * devicePixelRatio * frame / 10,
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();

    expect(
      tester.getRect(find.byType(MealDetailBottomSheet)).bottom,
      screen.height - keyboardHeight,
    );
    expect(getTrackedDay.reads, readsBefore);
  });

  testWidgets('a moving keyboard does not rebuild the page or the sheet', (
    tester,
  ) async {
    await pumpMealDetail(tester, Brightness.light);
    final field = find.descendant(
      of: find.byType(MealDetailBottomSheet),
      matching: find.byType(TextFormField),
    );
    expect(find.byType(CustomScrollView), findsOneWidget);
    expect(field, findsWidgets);

    var pageRebuilds = 0;
    var sheetRebuilds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is CustomScrollView) pageRebuilds++;
      if (element.widget is MealDetailBottomSheet) sheetRebuilds++;
    };
    try {
      // The keyboard slides up over ten frames and covers the home indicator
      // on the way, so both insets change.
      for (var frame = 1; frame <= 10; frame++) {
        tester.view.viewInsets = FakeViewPadding(
          bottom: keyboardHeight * devicePixelRatio * frame / 10,
        );
        tester.view.padding = FakeViewPadding(
          top: topInset * devicePixelRatio,
          bottom: math.max(
            0,
            (bottomInset - keyboardHeight * frame / 10) * devicePixelRatio,
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
    } finally {
      debugOnRebuildDirtyWidget = null;
    }

    expect(
      tester.getRect(find.byType(MealDetailBottomSheet)).bottom,
      screen.height - keyboardHeight,
      reason: 'the sheet must still follow the keyboard',
    );
    expect(pageRebuilds, 0);
    expect(sheetRebuilds, 0);
  });

  testWidgets('rotating with the keyboard up keeps the typed amount and '
      'focus', (tester) async {
    await pumpMealDetail(tester, Brightness.light);
    final amount = find
        .descendant(
          of: find.byType(MealDetailBottomSheet),
          matching: find.byType(EditableText),
        )
        .first;
    await tester.tap(amount);
    await tester.enterText(amount, '7');
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(1180, 820) * devicePixelRatio;
    tester.view.viewInsets = const FakeViewPadding(
      bottom: keyboardHeight * devicePixelRatio,
    );
    await tester.pumpAndSettle();

    final editable = tester.widget<EditableText>(amount);
    expect(editable.controller.text, '7');
    expect(editable.focusNode.hasFocus, isTrue);
    expect(
      tester.getRect(find.byType(MealDetailBottomSheet)).bottom,
      820 - keyboardHeight,
    );
  });

  for (final (brightness, palette) in [
    (Brightness.light, AppPalette.light),
    (Brightness.dark, AppPalette.dark),
  ]) {
    group('in ${brightness.name} theme', () {
      final mealDetailScaffold = find.descendant(
        of: find.byType(MealDetailScreen),
        matching: find.byType(Scaffold),
      );
      final bottomSheet = find.descendant(
        of: find.byType(MealDetailBottomSheet),
        matching: find.byType(BottomSheet),
      );
      final add = find.descendant(
        of: bottomSheet,
        matching: find.byIcon(Icons.add_rounded),
      );

      testWidgets('the page fills the status bar and home indicator areas', (
        tester,
      ) async {
        await pumpMealDetail(tester, brightness);

        expect(
          tester.getRect(mealDetailScaffold.first),
          Offset.zero & screen,
          reason: 'the page must cover the insets, or they show black',
        );
        expect(
          tester.widget<Scaffold>(mealDetailScaffold.first).backgroundColor,
          palette.canvas,
        );
        final appBar = find.descendant(
          of: find.byType(MealDetailScreen),
          matching: find.byType(AppBar),
        );
        expect(tester.getRect(appBar).top, 0);
        expect(tester.widget<AppBar>(appBar).backgroundColor, palette.surface);
        expect(
          tester.getRect(bottomSheet).bottom,
          screen.height,
          reason: 'the sheet surface paints behind the home indicator',
        );
      });

      testWidgets('the header and Add stay inside the safe area', (
        tester,
      ) async {
        await pumpMealDetail(tester, brightness);

        expect(
          tester.getRect(find.byIcon(Icons.edit_rounded)).top,
          greaterThanOrEqualTo(topInset),
        );
        final title = find.descendant(
          of: find.byType(MealTitleExpanded),
          matching: find.byType(RichText),
        );
        expect(tester.getRect(title.first).top, greaterThanOrEqualTo(topInset));
        expect(
          tester.getRect(add).bottom,
          lessThanOrEqualTo(screen.height - bottomInset),
        );
      });

      testWidgets('with the keyboard up, the sheet drops the home indicator '
          'gap', (tester) async {
        await pumpMealDetail(tester, brightness);
        final gapWithoutKeyboard =
            tester.getRect(bottomSheet).bottom - tester.getRect(add).bottom;

        // As on a device: the keyboard covers the home indicator, so the
        // engine reports no bottom padding while it is up.
        tester.view.viewInsets = const FakeViewPadding(
          bottom: keyboardHeight * devicePixelRatio,
        );
        tester.view.padding = const FakeViewPadding(
          top: topInset * devicePixelRatio,
        );
        await tester.pumpAndSettle();

        expect(
          tester.getRect(bottomSheet).bottom,
          screen.height - keyboardHeight,
        );
        expect(
          tester.getRect(bottomSheet).bottom - tester.getRect(add).bottom,
          gapWithoutKeyboard - bottomInset,
        );
      });
    });
  }

  group('in landscape', () {
    const cutout = 48.0;

    Future<(Rect, Rect)> pumpLandscape(
      WidgetTester tester, {
      required Size size,
      FakeViewPadding padding = const FakeViewPadding(
        left: cutout * devicePixelRatio,
        top: 24 * devicePixelRatio,
        bottom: 24 * devicePixelRatio,
      ),
    }) async {
      await pumpMealDetail(tester, Brightness.light);
      tester.view.physicalSize = size * devicePixelRatio;
      tester.view.padding = padding;
      tester.view.viewPadding = padding;
      await tester.pumpAndSettle();
      final sheet = find.descendant(
        of: find.byType(MealDetailBottomSheet),
        matching: find.byType(BottomSheet),
      );
      return (
        tester.getRect(
          find.descendant(of: sheet, matching: find.byType(Material)).first,
        ),
        tester.getRect(
          find.descendant(of: sheet, matching: find.bySubtype<FilledButton>()),
        ),
      );
    }

    testWidgets('a centred sheet clear of the cutout has even margins', (
      tester,
    ) async {
      final (sheet, add) = await pumpLandscape(
        tester,
        size: const Size(914, 411),
      );

      expect(sheet.left, greaterThan(cutout));
      expect(add.left - sheet.left, moreOrLessEquals(sheet.right - add.right));
    });

    testWidgets('a centred sheet clear of a cutout on the right has even '
        'margins', (tester) async {
      final (sheet, add) = await pumpLandscape(
        tester,
        size: const Size(914, 411),
        padding: const FakeViewPadding(right: cutout * devicePixelRatio),
      );

      expect(sheet.right, lessThan(914 - cutout));
      expect(add.left - sheet.left, moreOrLessEquals(sheet.right - add.right));
    });

    testWidgets('a sheet that reaches the cutout keeps Add clear of it', (
      tester,
    ) async {
      final (sheet, add) = await pumpLandscape(
        tester,
        size: const Size(600, 400),
      );

      expect(sheet.left, 0);
      expect(add.left, greaterThanOrEqualTo(cutout));
      // The sheet's own border is a pixel wide.
      expect(
        add.left - cutout,
        moreOrLessEquals(sheet.right - add.right, epsilon: 1),
      );
    });

    testWidgets('a sheet partly under the cutout moves only as far as it '
        'must', (tester) async {
      // 20 of the 48 points are beside the sheet already.
      final (sheet, add) = await pumpLandscape(
        tester,
        size: const Size(680, 400),
      );

      expect(sheet.left, 20);
      expect(
        (add.left - sheet.left) - (sheet.right - add.right),
        moreOrLessEquals(cutout - 20, epsilon: 2),
      );
    });

    testWidgets('a cutout on the right is handled the same', (tester) async {
      final (sheet, add) = await pumpLandscape(
        tester,
        size: const Size(600, 400),
        padding: const FakeViewPadding(right: cutout * devicePixelRatio),
      );

      expect(add.right, lessThanOrEqualTo(sheet.right - cutout));
    });
  });
}

class _FakeGetConfigUsecase implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeAddIntakeUsecase implements AddIntakeUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeAddTrackedDayUsecase implements AddTrackedDayUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetKcalGoalUsecase implements GetKcalGoalUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetMacroGoalUsecase implements GetMacroGoalUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetTrackedDayUsecase implements GetTrackedDayUsecase {
  int reads = 0;
  TrackedDayEntity? tracked;

  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async {
    reads++;
    return tracked;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeProductsRepository implements ProductsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeRemoteSearchCacheDataSource implements RemoteSearchCacheDataSource {
  @override
  Future<void> touch(String barcode) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetIntakeUsecase implements GetIntakeUsecase {
  @override
  Future<List<IntakeEntity>> getBreakfastIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeHomeBloc implements HomeBloc {
  @override
  void add(HomeEvent event) {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeDiaryBloc implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeCalendarDayBloc implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeCacheManager implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => const Stream<FileResponse>.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
