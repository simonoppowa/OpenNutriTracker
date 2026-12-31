import 'dart:math' as math;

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
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_favourites.dart';
import '../../helpers/test_l10n.dart';

// #1126: when the user has opted into raw units in Settings, the meal-detail
// dropdown must skip the serving default even for a food with a scalable
// serving. Off keeps the pre-existing behaviour — serving still wins.

const _nutriments = MealNutrimentsEntity(
  energyKcal100: 100,
  carbohydrates100: 10,
  fat100: 5,
  proteins100: 5,
  sugars100: 2,
  saturatedFat100: 1,
  fiber100: 1,
);

MealEntity _solidWithServing() => MealEntity(
      code: 'raw-units-test-solid',
      name: 'Solid product',
      url: null,
      mealQuantity: '100',
      mealUnit: 'g',
      servingQuantity: 30,
      servingUnit: 'g',
      servingSize: '30 g',
      nutriments: _nutriments,
      source: MealSourceEntity.custom,
    );

MealEntity _liquidWithServing() => MealEntity(
      code: 'raw-units-test-liquid',
      name: 'Liquid product',
      url: null,
      mealQuantity: '100',
      mealUnit: 'ml',
      servingQuantity: 250,
      servingUnit: 'ml',
      servingSize: '250 ml',
      nutriments: _nutriments,
      source: MealSourceEntity.custom,
    );

// Thin OFF search result: `source: off, detailed: false`, no serving fields.
// Opening this triggers `HydrateMealEvent`, which the bloc resolves through
// the products repository into the corresponding [_liquidHydratedOff] below.
MealEntity _liquidThinOff() => MealEntity(
      code: 'thin-off-liquid',
      name: 'Thin OFF liquid',
      url: null,
      mealQuantity: '100',
      mealUnit: 'ml',
      servingQuantity: null,
      servingUnit: null,
      servingSize: null,
      nutriments: _nutriments,
      source: MealSourceEntity.off,
    );

MealEntity _liquidHydratedOff() => MealEntity(
      code: 'thin-off-liquid',
      name: 'Thin OFF liquid',
      url: null,
      mealQuantity: '100',
      mealUnit: 'ml',
      servingQuantity: 250,
      servingUnit: 'ml',
      servingSize: '250 ml',
      nutriments: _nutriments,
      source: MealSourceEntity.off,
      detailed: true,
    );

// A custom food saved without the weight of a serving (#1751).
MealEntity _countedInServings() => MealEntity(
      code: 'raw-units-test-counted',
      name: 'Counted food',
      url: null,
      mealQuantity: null,
      mealUnit: 'g/ml',
      servingQuantity: MealEntity.countedServing,
      servingUnit: MealEntity.countedServingUnit,
      servingSize: null,
      nutriments: _nutriments,
      source: MealSourceEntity.custom,
    );

double _maxScrollOffset(WidgetTester tester) {
  final states = tester.stateList<ScrollableState>(find.byType(Scrollable));
  return states.fold<double>(0, (m, s) => math.max(m, s.position.pixels));
}

void main() {
  final getIt = GetIt.instance;
  MealDetailBloc? bloc;
  late bool defaultToRawFoodUnits;
  MealEntity? hydratedFor;

  setUp(() {
    bloc = null;
    defaultToRawFoodUnits = false;
    hydratedFor = null;
    getIt.registerLazySingleton<MealDetailBloc>(
      () => bloc = MealDetailBloc(
        _FakeAddIntakeUsecase(),
        _FakeAddTrackedDayUsecase(),
        _FakeGetKcalGoalUsecase(),
        _FakeGetMacroGoalUsecase(),
        _FakeGetTrackedDayUsecase(),
        _FakeProductsRepository(() => hydratedFor),
        _FakeRemoteSearchCacheDataSource(),
      ),
    );
    getIt.registerLazySingleton<GetConfigUsecase>(
      () => _FakeGetConfigUsecase(() => defaultToRawFoodUnits),
    );
    getIt.registerLazySingleton<GetIntakeUsecase>(_FakeGetIntakeUsecase.new);
    getIt.registerLazySingleton<CacheManager>(_FakeCacheManager.new);
    // #1307: the detail page's star.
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

  Future<void> pumpMealDetail(
    WidgetTester tester,
    MealEntity meal, {
    LogTrayItem? editing,
  }) async {
    // 600x800 leaves the CustomScrollView with a real maxScrollExtent, so
    // the scroll-offset assertion below can actually fail if the race guard
    // regresses. A taller viewport clamps `animateTo` to 0 and the test
    // passes vacuously.
    tester.view.physicalSize = const Size(600, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final LogTray? tray = editing == null ? null : (LogTray()..add(editing));
    if (tray != null) addTearDown(tray.dispose);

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
                  false,
                  logTray: tray,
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

  testWidgets(
    'off (default): scalable serving still selects the serving unit',
    (tester) async {
      defaultToRawFoodUnits = false;
      await pumpMealDetail(tester, _solidWithServing());

      expect(bloc!.state.selectedUnit, 'serving');
      expect(bloc!.state.totalQuantityConverted, '30.0');
      // The initial-selection writes to `quantityTextController` used to
      // scroll the calorie field into view, collapsing the app bar the
      // moment the screen opened. Guard should keep the view at the top.
      expect(_maxScrollOffset(tester), 0.0);
    },
  );

  testWidgets(
    'on: solid with a scalable serving lands on grams with 100 g',
    (tester) async {
      defaultToRawFoodUnits = true;
      await pumpMealDetail(tester, _solidWithServing());
      expect(bloc!.state.selectedUnit, 'g');
      expect(bloc!.state.totalQuantityConverted, '100.0');
      expect(_maxScrollOffset(tester), 0.0);
    },
  );

  testWidgets(
    'on: liquid with a scalable serving lands on ml with 100 ml',
    (tester) async {
      defaultToRawFoodUnits = true;
      await pumpMealDetail(tester, _liquidWithServing());

      expect(bloc!.state.selectedUnit, 'ml');
      expect(bloc!.state.totalQuantityConverted, '100.0');
      expect(_maxScrollOffset(tester), 0.0);
    },
  );

  testWidgets(
    'off: thin OFF liquid hydrates to a serving-carrying full product '
    'and lands on serving',
    (tester) async {
      defaultToRawFoodUnits = false;
      hydratedFor = _liquidHydratedOff();
      await pumpMealDetail(tester, _liquidThinOff());

      expect(bloc!.state.selectedUnit, 'serving');
      expect(bloc!.state.totalQuantityConverted, '250.0');
      expect(_maxScrollOffset(tester), 0.0);
    },
  );

  testWidgets(
    'on: thin OFF liquid hydrates but the raw-units preference still '
    'wins, landing on ml/100',
    (tester) async {
      defaultToRawFoodUnits = true;
      hydratedFor = _liquidHydratedOff();
      await pumpMealDetail(tester, _liquidThinOff());

      expect(bloc!.state.selectedUnit, 'ml');
      expect(bloc!.state.totalQuantityConverted, '100.0');
      expect(_maxScrollOffset(tester), 0.0);
    },
  );

  for (final raw in [false, true]) {
    testWidgets('a food without a weight opens as one serving, with no '
        'weight on the screen (raw units: $raw)', (tester) async {
      defaultToRawFoodUnits = raw;
      await pumpMealDetail(tester, _countedInServings());

      expect(bloc!.state.selectedUnit, 'serving');
      expect(bloc!.state.totalQuantityConverted, '100.0');
      expect(find.text(' / 1 serving'), findsOneWidget);
      expect(find.text(l10nEn.per100gmlLabel), findsNothing);
      expect(find.textContaining('100 g'), findsNothing);

      final dropdown = tester.widget<DropdownButton<String>>(
        find.byType(DropdownButton<String>),
      );
      expect(dropdown.items!.map((i) => i.value), ['serving']);
      expect(dropdown.value, 'serving');
      expect(tester.takeException(), isNull);
    });
  }

  // A row on the add-food screen's To-log list reopens with its own amount,
  // whatever the defaults or the hydrated record would have picked.
  group('reopened from a To-log row', () {
    LogTrayItem row(
      MealEntity meal,
      double quantity,
      String unit,
      double amount,
    ) => LogTrayItem(
      meal: meal,
      unit: unit,
      amount: amount,
      amountLabel: '',
      quantity: quantity,
      selectedUnit: unit,
    );

    String quantityField(WidgetTester tester) => tester
        .widget<TextField>(
          find
              .descendant(
                of: find.byType(MealDetailBottomSheet),
                matching: find.byType(TextField),
              )
              .first,
        )
        .controller!
        .text;

    testWidgets('two servings open as two servings', (tester) async {
      final meal = _solidWithServing();
      await pumpMealDetail(tester, meal, editing: row(meal, 2, 'serving', 60));

      expect(bloc!.state.selectedUnit, 'serving');
      expect(bloc!.state.totalQuantityConverted, '60.0');
      expect(quantityField(tester), '2');
      expect(find.text(l10nEn.buttonSaveLabel), findsOneWidget);
      expect(_maxScrollOffset(tester), 0.0);
    });

    testWidgets('the raw-units preference does not override it', (
      tester,
    ) async {
      defaultToRawFoodUnits = true;
      final meal = _solidWithServing();
      await pumpMealDetail(tester, meal, editing: row(meal, 3, 'serving', 90));

      expect(bloc!.state.selectedUnit, 'serving');
      expect(bloc!.state.totalQuantityConverted, '90.0');
      expect(quantityField(tester), '3');
    });

    testWidgets('a serving found by hydration does not override it', (
      tester,
    ) async {
      hydratedFor = _liquidHydratedOff();
      final meal = _liquidThinOff();
      await pumpMealDetail(tester, meal, editing: row(meal, 330, 'ml', 330));

      expect(bloc!.state.selectedUnit, 'ml');
      expect(bloc!.state.totalQuantityConverted, '330.0');
      expect(quantityField(tester), '330');
    });

    testWidgets('a unit hydration takes away is swapped, keeping the amount', (
      tester,
    ) async {
      // Read as a solid from the thin hit, a drink once the full record
      // arrives: the dropdown no longer lists g.
      final thin = MealEntity(
        code: 'thin-off-turns-liquid',
        name: 'Thin OFF drink',
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: null,
        servingSize: null,
        nutriments: _nutriments,
        source: MealSourceEntity.off,
      );
      hydratedFor = MealEntity(
        code: 'thin-off-turns-liquid',
        name: 'Thin OFF drink',
        url: null,
        mealQuantity: '100',
        mealUnit: 'ml',
        servingQuantity: null,
        servingUnit: null,
        servingSize: null,
        nutriments: _nutriments,
        source: MealSourceEntity.off,
        detailed: true,
      );
      await pumpMealDetail(tester, thin, editing: row(thin, 200, 'g', 200));

      expect(bloc!.state.selectedUnit, 'ml');
      expect(bloc!.state.totalQuantityConverted, '200.0');
      expect(quantityField(tester), '200');
    });

    testWidgets('a weight for a food that lost it opens as one serving', (
      tester,
    ) async {
      final meal = _countedInServings();
      await pumpMealDetail(tester, meal, editing: row(meal, 250, 'g', 250));

      expect(bloc!.state.selectedUnit, 'serving');
      expect(quantityField(tester), '1');
      expect(bloc!.state.totalQuantityConverted, '100.0');
    });

    testWidgets('a unit the screen does not offer opens as its weight', (
      tester,
    ) async {
      // A Describe row's second portion: the dropdown has no "serving#2".
      final meal = _solidWithServing();
      await pumpMealDetail(
        tester,
        meal,
        editing: row(meal, 2, 'serving#2', 85),
      );

      expect(bloc!.state.selectedUnit, 'g');
      expect(bloc!.state.totalQuantityConverted, '85.0');
      expect(quantityField(tester), '85');
    });
  });
}

class _FakeGetConfigUsecase implements GetConfigUsecase {
  final bool Function() defaultToRawFoodUnitsProvider;

  _FakeGetConfigUsecase(this.defaultToRawFoodUnitsProvider);

  @override
  Future<ConfigEntity> getConfig() async {
    return ConfigEntity(
      true,
      true,
      false,
      AppThemeEntity.system,
      defaultToRawFoodUnits: defaultToRawFoodUnitsProvider(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeAddIntakeUsecase implements AddIntakeUsecase {
  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async {}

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
  final MealEntity? Function() hydratedProvider;

  _FakeProductsRepository(this.hydratedProvider);

  @override
  Future<MealEntity> getOFFProductByBarcode(
    String barcode, {
    String? knownName,
  }) async {
    final hydrated = hydratedProvider();
    if (hydrated == null) {
      throw StateError('No hydrated product configured for barcode $barcode');
    }
    return hydrated;
  }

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
