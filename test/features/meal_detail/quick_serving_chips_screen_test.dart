import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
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
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/util/estimated_meal.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/daily_kcal_overview.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_nutriments_table.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_favourites.dart';
import '../../helpers/test_l10n.dart';

// Screen-level counterpart to `quick_serving_chips_widget_test.dart`.
// Drives the real [MealDetailScreen] with a scalable-serving solid product
// (30 g serving), taps a chip through its Semantics identifier, and
// asserts against [MealDetailBloc]'s state — not just the widget callback.
// This is the coverage #577 asks for: chip -> unit switch + converted
// quantity + typing after the chip keeps the chip's unit.

const _nutriments = MealNutrimentsEntity(
  energyKcal100: 100,
  carbohydrates100: 10,
  fat100: 5,
  proteins100: 5,
  sugars100: 2,
  saturatedFat100: 1,
  fiber100: 1,
);

MealEntity _solidThirtyGramServing() => MealEntity(
      code: 'chip-screen-test',
      name: 'Test product',
      url: null,
      mealQuantity: null,
      mealUnit: 'g',
      servingQuantity: 30,
      servingUnit: 'g',
      servingSize: '30 g',
      nutriments: _nutriments,
      source: MealSourceEntity.custom,
    );

// #1755: an Open Food Facts food whose package weight is known.
MealEntity _packaged({
  String package = '42',
  String unit = 'g',
  double? serving,
  bool detailed = true,
}) => MealEntity(
      code: '4000000000001',
      name: 'Granola bar',
      url: null,
      mealQuantity: package,
      mealUnit: unit,
      servingQuantity: serving,
      servingUnit: unit,
      servingSize: null,
      nutriments: _nutriments,
      source: MealSourceEntity.off,
      detailed: detailed,
    );

void main() {
  final getIt = GetIt.instance;
  MealDetailBloc? bloc;
  late List<IntakeEntity> logged;
  late bool rawFoodUnits;
  MealEntity? hydrated;
  late FakeFavourites favourites;

  setUp(() {
    bloc = null;
    logged = [];
    rawFoodUnits = false;
    hydrated = null;
    getIt.registerLazySingleton<MealDetailBloc>(
      () => bloc = MealDetailBloc(
        _FakeAddIntakeUsecase(logged),
        _FakeAddTrackedDayUsecase(),
        _FakeGetKcalGoalUsecase(),
        _FakeGetMacroGoalUsecase(),
        _FakeGetTrackedDayUsecase(),
        _FakeProductsRepository(() => hydrated),
        _FakeRemoteSearchCacheDataSource(),
      ),
    );
    getIt.registerLazySingleton<GetConfigUsecase>(
      () => _FakeGetConfigUsecase(() => rawFoodUnits),
    );
    getIt.registerLazySingleton<GetIntakeUsecase>(_FakeGetIntakeUsecase.new);
    getIt.registerLazySingleton<CacheManager>(_FakeCacheManager.new);
    // #1307: the detail page's star.
    favourites = FakeFavourites();
    getIt.registerFactory<FavouriteToggleBloc>(
      () => FavouriteToggleBloc(favourites.get, favourites.toggle),
    );
    getIt.registerLazySingleton<HomeBloc>(_FakeHomeBloc.new);
    getIt.registerLazySingleton<DiaryBloc>(_FakeDiaryBloc.new);
    getIt.registerLazySingleton<CalendarDayBloc>(_FakeCalendarDayBloc.new);
  });

  tearDown(() async {
    await bloc?.close();
    await getIt.reset();
  });

  Future<void> pumpMealDetail(
    WidgetTester tester,
    MealEntity meal, {
    bool imperial = false,
    LogTrayItem? editing,
    LogTray? tray,
    Size size = const Size(1080, 2400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final navigatorKey = GlobalKey<NavigatorState>();
    Route<void> routeFor(RouteSettings settings) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => const MealDetailScreen(),
      );
    }

    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          navigatorKey: navigatorKey,
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          initialRoute: NavigationOptions.mealDetailRoute,
          onGenerateInitialRoutes: (_) => [
            routeFor(
              RouteSettings(
                name: NavigationOptions.mealDetailRoute,
                arguments: MealDetailScreenArguments(
                  meal,
                  IntakeTypeEntity.breakfast,
                  DateTime(2026, 9, 14),
                  imperial,
                  logTray: editing == null ? tray : (LogTray()..add(editing)),
                  editingTrayItem: editing,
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

  Finder chip(String id) => find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.identifier == 'meal-detail-chip-$id',
      );

  Future<void> expectNutritionAboveFooter(WidgetTester tester) async {
    final scroll = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView),
    );
    final position = scroll.controller!.position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(position.pixels, position.maxScrollExtent);

    final table = find.descendant(
      of: find.byType(MealDetailNutrimentsTable),
      matching: find.byType(Table),
    );
    final protein = find.descendant(
      of: table,
      matching: find.text(l10nEn.proteinLabel),
    );
    final value = find.descendant(of: table, matching: find.text('5.0g')).last;
    final footerTop = tester.getTopLeft(find.byType(MealDetailBottomSheet)).dy;
    final headerBottom = tester.getBottomLeft(find.byType(DailyKcalOverview)).dy;
    for (final cell in [protein, value]) {
      final rowCell = find
          .ancestor(of: cell, matching: find.byType(Padding))
          .first;
      final rect = tester.getRect(rowCell);
      expect(rect.top, greaterThanOrEqualTo(headerBottom));
      expect(
        rect.bottom,
        lessThanOrEqualTo(footerTop),
        reason: 'Final nutrition cell $rect must clear footer at $footerTop',
      );
    }
    expect(tester.takeException(), isNull);
  }

  for (final toList in [false, true]) {
    testWidgets('portrait nutrition clears two-action footer; '
        '${toList ? "Add to list" : "Add"} remains usable', (tester) async {
      final tray = LogTray();
      addTearDown(tray.dispose);
      await pumpMealDetail(
        tester,
        _solidThirtyGramServing(),
        tray: tray,
        size: const Size(393, 852),
      );
      expect(find.text(l10nEn.addLabel), findsOneWidget);
      expect(find.text(l10nEn.addToListLabel), findsOneWidget);
      await expectNutritionAboveFooter(tester);
      final add = find.bySemanticsIdentifier('meal-detail-add');
      final list = find.bySemanticsIdentifier('meal-detail-add-to-list');
      expect(add.hitTestable(), findsOneWidget);
      expect(list.hitTestable(), findsOneWidget);
      await tester.tap(toList ? list : add);
      await tester.pumpAndSettle();
      expect(logged.length, toList ? 0 : 1);
      expect(tray.length, toList ? 1 : 0);
    });
  }

  testWidgets(
    'safe insets and keyboard keep one-action nutrition and Add usable',
    (tester) async {
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      await pumpMealDetail(
        tester,
        _solidThirtyGramServing(),
        size: const Size(430, 932),
      );
      await tester.tap(find.byType(TextFormField).first);
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      await expectNutritionAboveFooter(tester);
      expect(
        find.bySemanticsIdentifier('meal-detail-add-to-list'),
        findsNothing,
      );
      final add = find.bySemanticsIdentifier('meal-detail-add');
      expect(add.hitTestable(), findsOneWidget);
      expect(tester.getBottomLeft(add).dy, lessThanOrEqualTo(932 - 240));
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(logged.length, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '0.5x on a 30 g serving lands 15 g in state.totalQuantityConverted',
    (tester) async {
      await pumpMealDetail(tester, _solidThirtyGramServing());

      // Baseline from _applyInitialSelection: quantity 1, unit 'serving'
      // -> 1 x 30 g = 30 g.
      expect(bloc!.state.selectedUnit, 'serving');
      expect(bloc!.state.totalQuantityConverted, '30.0');

      await tester.tap(chip('half-serving'));
      await tester.pumpAndSettle();

      expect(bloc!.state.selectedUnit, 'serving');
      expect(bloc!.state.totalQuantityConverted, '15.0');
    },
  );

  testWidgets(
    'typing after tapping the half-serving chip keeps the chip unit '
    'and recomputes against it',
    (tester) async {
      await pumpMealDetail(tester, _solidThirtyGramServing());

      await tester.tap(chip('half-serving'));
      await tester.pumpAndSettle();
      expect(bloc!.state.totalQuantityConverted, '15.0');

      // The bottom-sheet quantity field is the enabled TextFormField; typing
      // '3' replaces the chip's 0.5 and recomputes 3 x 30 g = 90 g while the
      // unit stays 'serving'.
      final field = find.byType(TextFormField).first;
      await tester.enterText(field, '3');
      await tester.pumpAndSettle();

      expect(bloc!.state.selectedUnit, 'serving');
      expect(bloc!.state.totalQuantityConverted, '90.0');
    },
  );

  testWidgets(
    '100 g chip from a serving unit switches state.selectedUnit to g',
    (tester) async {
      await pumpMealDetail(tester, _solidThirtyGramServing());

      expect(bloc!.state.selectedUnit, 'serving');

      await tester.tap(chip('100g'));
      await tester.pumpAndSettle();

      expect(bloc!.state.selectedUnit, 'g');
      expect(bloc!.state.totalQuantityConverted, '100.0');
    },
  );

  group('a package of known weight (#1755)', () {
    String quantity(WidgetTester tester) => tester
        .widget<TextFormField>(find.byType(TextFormField).first)
        .controller!
        .text;

    testWidgets('is what a small one opens on, logged as its weight', (
      tester,
    ) async {
      await pumpMealDetail(tester, _packaged());

      expect(bloc!.state.selectedUnit, 'g#package');
      expect(quantity(tester), '1');
      expect(bloc!.state.totalQuantityConverted, '42.0');
      expect(find.text(' / 42 g'), findsOneWidget);
      // The dropdown and the chip.
      expect(find.text('1 package (42 g)'), findsNWidgets(2));

      await bloc!.addIntake(
        tester.element(find.byType(MealDetailScreen)),
        bloc!.state.selectedUnit,
        bloc!.state.totalQuantityConverted,
        IntakeTypeEntity.breakfast,
        _packaged(),
        DateTime(2026, 9, 14),
      );
      // The published unit vocabulary: exports and QR codes know "g".
      expect(logged.single.unit, 'g');
      expect(logged.single.amount, 42);
    });

    testWidgets('opens in ounces for imperial users', (tester) async {
      await pumpMealDetail(tester, _packaged(), imperial: true);

      expect(bloc!.state.totalQuantityConverted, '42.0');
      expect(find.text(' / 1.48 oz'), findsOneWidget);
      expect(find.text('1 package (1.48 oz)'), findsNWidgets(2));
    });

    testWidgets('a can is what it opens on', (tester) async {
      await pumpMealDetail(tester, _packaged(package: '330', unit: 'ml'));
      expect(bloc!.state.selectedUnit, 'ml#package');
      expect(bloc!.state.totalQuantityConverted, '330.0');
    });

    testWidgets('a large bottle still opens on 100 ml', (tester) async {
      await pumpMealDetail(tester, _packaged(package: '1500', unit: 'ml'));
      expect(bloc!.state.selectedUnit, 'ml');
      expect(bloc!.state.totalQuantityConverted, '100.0');
      expect(chip('one-package'), findsOneWidget);
    });

    testWidgets('a large one is offered but not the default', (tester) async {
      await pumpMealDetail(tester, _packaged(package: '500'));
      expect(bloc!.state.selectedUnit, 'g');
      expect(bloc!.state.totalQuantityConverted, '100.0');

      await tester.tap(chip('one-package'));
      await tester.pumpAndSettle();
      expect(bloc!.state.selectedUnit, 'g#package');
      expect(bloc!.state.totalQuantityConverted, '500.0');

      await tester.enterText(find.byType(TextFormField).first, '0.5');
      await tester.pumpAndSettle();
      expect(bloc!.state.totalQuantityConverted, '250.0');
    });

    testWidgets('a serving size stays the default', (tester) async {
      await pumpMealDetail(tester, _packaged(serving: 21));
      expect(bloc!.state.selectedUnit, 'serving');
      expect(bloc!.state.totalQuantityConverted, '21.0');
      expect(chip('one-package'), findsOneWidget);
    });

    testWidgets('stands in for a serving size of zero', (tester) async {
      await pumpMealDetail(tester, _packaged(serving: 0));
      expect(bloc!.state.selectedUnit, 'g#package');
      expect(bloc!.state.totalQuantityConverted, '42.0');
    });

    testWidgets('a large one with a serving size of zero opens on 100 g', (
      tester,
    ) async {
      await pumpMealDetail(tester, _packaged(package: '500', serving: 0));
      expect(bloc!.state.selectedUnit, 'g');
      expect(bloc!.state.totalQuantityConverted, '100.0');
    });

    testWidgets('a row on the "To log" list reopens on its packages', (
      tester,
    ) async {
      await pumpMealDetail(
        tester,
        _packaged(),
        editing: LogTrayItem(
          meal: _packaged(),
          unit: 'g',
          amount: 84,
          amountLabel: '2 packages',
          quantity: 2,
          selectedUnit: 'g#package',
        ),
      );
      expect(bloc!.state.selectedUnit, 'g#package');
      expect(quantity(tester), '2');
      expect(bloc!.state.totalQuantityConverted, '84.0');
    });

    testWidgets('such a row opens as its weight when the package is gone', (
      tester,
    ) async {
      final meal = _packaged(package: '');
      await pumpMealDetail(
        tester,
        meal,
        editing: LogTrayItem(
          meal: meal,
          unit: 'g',
          amount: 84,
          amountLabel: '2 packages',
          quantity: 2,
          selectedUnit: 'g#package',
        ),
      );
      expect(tester.takeException(), isNull);
      expect(bloc!.state.selectedUnit, 'g');
      expect(quantity(tester), '84');
    });

    testWidgets('one that equals the serving is not offered twice', (
      tester,
    ) async {
      await pumpMealDetail(tester, _packaged(serving: 42));
      expect(bloc!.state.selectedUnit, 'serving');
      expect(chip('one-package'), findsNothing);
      expect(find.textContaining('package'), findsNothing);
    });

    testWidgets('the raw-units preference still opens on 100 g', (
      tester,
    ) async {
      rawFoodUnits = true;
      await pumpMealDetail(tester, _packaged());
      expect(bloc!.state.selectedUnit, 'g');
      expect(bloc!.state.totalQuantityConverted, '100.0');
      expect(chip('one-package'), findsOneWidget);
    });

    testWidgets('gives way to a serving size the full record brings', (
      tester,
    ) async {
      // The package is the serving, so the unit it opened on goes away.
      hydrated = _packaged(serving: 42);
      await pumpMealDetail(tester, _packaged(detailed: false));

      expect(tester.takeException(), isNull);
      expect(bloc!.state.selectedUnit, 'serving');
      expect(bloc!.state.totalQuantityConverted, '42.0');
      expect(chip('one-package'), findsNothing);
    });
  });

  testWidgets('a counted AI estimate is marked and only counts servings', (
    tester,
  ) async {
    // #1640: nobody weighed it, so no unit may turn it into grams.
    await pumpMealDetail(
      tester,
      estimatedMeal(
        const ParsedMealItem(query: 'kottu roti', quantity: 2, unit: null),
        const MealEstimate(kcal: 520, carbs: 60, fat: 20, protein: 25),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text(l10nEn.aiEstimateLabel), findsWidgets);
    expect(bloc!.state.selectedUnit, 'serving');
    expect(find.text(l10nEn.perServingLabel), findsOneWidget);
    expect(find.text(l10nEn.per100gmlLabel), findsNothing);
    expect(chip('100g'), findsNothing);
    final units = tester.widget<DropdownButton<String>>(
      find.byType(DropdownButton<String>),
    );
    expect(units.items!.map((i) => i.value), ['serving']);
  });

  testWidgets('the app bar star favourites the food and unstars it', (
    tester,
  ) async {
    // #1307: starring from the detail page, with nothing logged.
    final meal = _solidThirtyGramServing();
    await pumpMealDetail(tester, meal);
    final star = find.byWidgetPredicate(
      (w) =>
          w is Semantics &&
          w.properties.identifier == 'meal-detail-favourite',
    );
    expect(find.byTooltip(l10nEn.favouriteAddTooltip), findsOneWidget);

    await tester.tap(star);
    await tester.pumpAndSettle();

    expect(favourites.contains(meal), isTrue);
    expect(find.byTooltip(l10nEn.favouriteRemoveTooltip), findsOneWidget);
    expect(find.byType(MealDetailScreen), findsOneWidget);

    await tester.tap(star);
    await tester.pumpAndSettle();

    expect(favourites.contains(meal), isFalse);
    expect(find.byTooltip(l10nEn.favouriteAddTooltip), findsOneWidget);
  });

  testWidgets('the app bar\'s edit button says what it does', (tester) async {
    await pumpMealDetail(tester, _solidThirtyGramServing());

    expect(find.byTooltip(l10nEn.editMealLabel), findsOneWidget);
  });
}

class _FakeGetConfigUsecase implements GetConfigUsecase {
  final bool Function() rawFoodUnits;

  _FakeGetConfigUsecase(this.rawFoodUnits);

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
        true,
        true,
        false,
        AppThemeEntity.system,
        defaultToRawFoodUnits: rawFoodUnits(),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeAddIntakeUsecase implements AddIntakeUsecase {
  final List<IntakeEntity> logged;

  _FakeAddIntakeUsecase(this.logged);

  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async =>
      logged.add(intakeEntity);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeAddTrackedDayUsecase implements AddTrackedDayUsecase {
  @override
  Future<bool> hasTrackedDay(DateTime day) async => true;

  @override
  Future<void> addDayCaloriesTracked(DateTime day, double kcal) async {}

  @override
  Future<void> addDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {}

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
  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async =>
      TrackedDayEntity(
        day: day,
        calorieGoal: 2200,
        caloriesTracked: 800,
        carbsGoal: 250,
        carbsTracked: 100,
        fatGoal: 70,
        fatTracked: 30,
        proteinGoal: 120,
        proteinTracked: 50,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeProductsRepository implements ProductsRepository {
  final MealEntity? Function() hydrated;

  _FakeProductsRepository(this.hydrated);

  @override
  Future<MealEntity> getOFFProductByBarcode(
    String barcode, {
    String? knownName,
  }) async => hydrated() ?? (throw StateError('No product for $barcode'));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeRemoteSearchCacheDataSource implements RemoteSearchCacheDataSource {
  @override
  Future<void> touch(String barcode) async {}

  @override
  MealDBO? getDetailedByBarcode(String barcode) => null;

  @override
  Future<void> cache(MealDBO meal) async {}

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
  }) async =>
      [];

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
  }) =>
      const Stream<FileResponse>.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
