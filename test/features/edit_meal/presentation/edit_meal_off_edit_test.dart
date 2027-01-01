import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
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
import 'package:opennutritracker/features/add_meal/data/dto/off/off_product_dto.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_food_dto.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/off_disclaimer.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/fake_favourites.dart';
import '../../../helpers/test_l10n.dart';

// #1597, on the real screens: open an Open Food Facts food, correct it with
// the edit pencil, save, log it. Open Food Facts keeps answering with the
// record it had, so anything that asks it again shows up as a lost edit.

/// The product from the report as Open Food Facts returns it: no nutrition.
OFFProductDTO _product() => OFFProductDTO.fromJson(const {
  'code': '4061458245067',
  'product_name': 'Speiseröhre',
  'nutriments': <String, dynamic>{},
});

MealEntity _scanned() => MealEntity.fromOFFProduct(_product(), detailed: true);

MealEntity _searchHit() => MealEntity.fromOFFProduct(_product());

/// The same product with what a search hit lacks.
MealEntity _fullRecord() => MealEntity.fromOFFProduct(
  OFFProductDTO.fromJson(const {
    'code': '4061458245067',
    'product_name': 'Speiseröhre',
    'serving_size': '30 g',
    'serving_quantity': 30,
    'nutriments': <String, dynamic>{'vitamin-c_100g': 0.05},
  }),
  detailed: true,
);

/// A food from the backend's tables (USDA, BLS, ...), which nothing hydrates.
MealEntity _backendFood() => MealEntity.fromSpFood(
  SpFoodDTO.fromJson(const {
    'food_id': 456,
    'source': 'bls',
    'source_code': 'C123',
    'name': 'Muesli',
    'energy_kcal_100': 400.0,
    'carbohydrates_100': 60.0,
    'fat_100': 12.0,
    'proteins_100': 8.0,
  }),
);

void main() {
  final getIt = GetIt.instance;
  final logged = <IntakeEntity>[];
  late _FakeProductsRepository products;
  late _FakeRemoteSearchCache cache;
  late _FakeCustomMealDataSource library;

  setUp(() {
    logged.clear();
    products = _FakeProductsRepository();
    cache = _FakeRemoteSearchCache();
    library = _FakeCustomMealDataSource();
    getIt.registerFactory<MealDetailBloc>(
      () => MealDetailBloc(
        _FakeAddIntakeUsecase(logged),
        _FakeAddTrackedDayUsecase(),
        _FakeGetKcalGoalUsecase(),
        _FakeGetMacroGoalUsecase(),
        _FakeGetTrackedDayUsecase(),
        products,
        cache,
      ),
    );
    getIt.registerFactory<EditMealBloc>(
      () => EditMealBloc(
        _FakeGetConfigUsecase(),
        library,
        _FakeConfigRepository(),
        _FakeFavouriteMealRepository(),
        _FakeIntakeRepository(),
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

  tearDown(() => getIt.reset());

  /// [settle] is off while the full record is still loading: its progress
  /// indicator never stops animating.
  Future<void> pumpDetail(
    WidgetTester tester,
    MealEntity meal, {
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Route<void> routeFor(RouteSettings settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => switch (settings.name) {
        NavigationOptions.mealDetailRoute => const MealDetailScreen(),
        NavigationOptions.editMealRoute => const EditMealScreen(),
        _ => Scaffold(body: Text('${settings.name}-stub')),
      },
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          // A new app per pump, so a second one opens a fresh detail page.
          key: UniqueKey(),
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          onGenerateInitialRoutes: (_) => [
            routeFor(const RouteSettings(name: NavigationOptions.mainRoute)),
            routeFor(
              RouteSettings(
                name: NavigationOptions.mealDetailRoute,
                arguments: MealDetailScreenArguments(
                  meal,
                  IntakeTypeEntity.dinner,
                  DateTime(2026, 11, 9),
                  false,
                ),
              ),
            ),
          ],
          onGenerateRoute: routeFor,
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump();
    }
  }

  MealEntity shown(WidgetTester tester) => tester
      .widget<MealDetailBottomSheet>(find.byType(MealDetailBottomSheet))
      .product;

  Future<void> typeInto(WidgetTester tester, String label, String text) async {
    final field = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          (w.decoration?.labelText?.startsWith(label) ?? false),
    );
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
  }

  Future<void> correctAndSave(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.edit_rounded));
    await tester.pumpAndSettle();
    // 4·20 + 9·10 + 4·20 = 250, so the consistency warning stays away.
    await typeInto(tester, l10nEn.mealEnergyLabel, '250');
    await typeInto(tester, l10nEn.mealCarbsLabel, '20');
    await typeInto(tester, l10nEn.mealFatLabel, '10');
    await typeInto(tester, l10nEn.mealProteinLabel, '20');
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.editMealLabel), findsNothing);
  }

  void expectTyped(MealEntity meal) {
    expect(meal.nutriments.energyKcal100, 250);
    expect(meal.nutriments.carbohydrates100, 20);
    expect(meal.nutriments.fat100, 10);
    expect(meal.nutriments.proteins100, 20);
  }

  for (final (origin, open) in [
    ('a scanned product', _scanned),
    ('a search result', _searchHit),
    ('a backend food', _backendFood),
  ]) {
    testWidgets('$origin keeps the typed values on the page, in the log and '
        'when picked from Recents', (tester) async {
      await pumpDetail(tester, open());
      await correctAndSave(tester);
      expectTyped(shown(tester));
      // "Save for next time" is ticked, so it is one of the user's foods now.
      final saved = MealEntity.fromMealDBO(library.saved.single);
      expect(saved.source, MealSourceEntity.custom);
      expect(saved.code, open().code);
      expectTyped(saved);

      await tester.tap(find.widgetWithText(FilledButton, l10nEn.addLabel));
      await tester.pumpAndSettle();
      expectTyped(logged.single.meal);

      // Recents hands back the logged snapshot as Hive stored it.
      final fetchesBefore = products.fetches;
      final recent = MealEntity.fromMealDBO(
        MealDBO.fromMealEntity(logged.single.meal),
      );
      await pumpDetail(tester, recent);
      expectTyped(shown(tester));
      expect(products.fetches, fetchesBefore);
    });
  }

  testWidgets('a backend food still credits its database after an edit', (
    tester,
  ) async {
    await pumpDetail(tester, _backendFood());
    await correctAndSave(tester);

    expect(
      find.text(
        l10nEn.additionalInfoLabelSource(
          SPConst.foodSourceDisplayNames['bls']!,
        ),
      ),
      findsOneWidget,
    );
    expect(find.text(l10nEn.additionalInfoLabelFDC), findsNothing);
  });

  for (final (origin, url) in [
    ('with a link', 'https://world.openfoodfacts.org/product/4061458245067'),
    ('without one', null),
  ]) {
    testWidgets('a saved Open Food Facts food $origin still credits it', (
      tester,
    ) async {
      final product = OFFProductDTO.fromJson({
        'code': '4061458245067',
        'product_name': 'Speiseröhre',
        'url': url,
        'nutriments': const <String, dynamic>{},
      });
      await pumpDetail(
        tester,
        MealEntity.fromOFFProduct(product, detailed: true),
      );
      await correctAndSave(tester);

      expect(shown(tester).source, MealSourceEntity.custom);
      expect(find.byType(OffDisclaimer), findsOneWidget);
    });
  }

  testWidgets('a food made from scratch credits no database', (tester) async {
    await pumpDetail(
      tester,
      MealEntity(
        code: '3f2b8c1e-0000-4000-8000-000000000000',
        name: 'Soup',
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: null,
        servingSize: null,
        nutriments: _fullRecord().nutriments,
        source: MealSourceEntity.custom,
      ),
    );
    await correctAndSave(tester);

    expect(find.byType(OffDisclaimer), findsNothing);
    expect(find.text(l10nEn.additionalInfoLabelFDC), findsNothing);
  });

  testWidgets('a value cleared on a second edit stays cleared', (tester) async {
    await pumpDetail(tester, _scanned());
    await correctAndSave(tester);

    await tester.tap(find.byIcon(Icons.edit_rounded));
    await tester.pumpAndSettle();
    await typeInto(tester, l10nEn.mealCarbsLabel, '');
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();

    final meal = shown(tester);
    expect(meal.nutriments.carbohydrates100, isNull);
    expect(meal.nutriments.energyKcal100, 250);
  });

  // A search hit has no serving and few nutrients. An edit made before the
  // full record arrived was saved as if it were that record, so nothing ever
  // fetched the rest.
  group('a search result whose full record is still loading', () {
    Future<Completer<MealEntity>> open(WidgetTester tester) async {
      final loading = Completer<MealEntity>();
      products.pending = loading;
      cache.empty = true;
      await pumpDetail(tester, _searchHit(), settle: false);
      return loading;
    }

    Future<void> tapPencil(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.edit_rounded), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets(
      'can be edited once it has arrived, and keeps what it brought',
      (tester) async {
        final loading = await open(tester);
        await tapPencil(tester);
        expect(find.byType(EditMealScreen), findsNothing);

        loading.complete(_fullRecord());
        await tester.pumpAndSettle();
        await correctAndSave(tester);

        final meal = shown(tester);
        expectTyped(meal);
        expect(meal.servingQuantity, 30);
        expect(meal.nutriments.vitaminC100, 50);
      },
    );

    testWidgets('can be edited after the loading failed', (tester) async {
      final loading = await open(tester);
      loading.completeError(Exception('offline'));
      await tester.pumpAndSettle();

      await correctAndSave(tester);
      expectTyped(shown(tester));
    });
  });
}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _FakeConfigRepository extends Fake implements ConfigRepository {
  @override
  Future<String?> getCustomMealFormMode() async =>
      CustomMealFormMode.advanced.name;
}

class _FakeCustomMealDataSource extends Fake implements CustomMealDataSource {
  final saved = <MealDBO>[];

  @override
  List<MealDBO> getAllCustomMeals() => saved;

  @override
  Future<void> saveCustomMeal(MealDBO meal, {MealDBO? previous}) async => saved
    ..removeWhere((other) => other.code == meal.code)
    ..add(meal);
}

class _FakeFavouriteMealRepository extends Fake
    implements FavouriteMealRepository {
  @override
  Future<void> moveFavourite(MealEntity previous, MealEntity updated) async {}
}

class _FakeIntakeRepository extends Fake implements IntakeRepository {}

class _FakeAddIntakeUsecase extends Fake implements AddIntakeUsecase {
  _FakeAddIntakeUsecase(this.logged);

  final List<IntakeEntity> logged;

  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async =>
      logged.add(intakeEntity);
}

class _FakeAddTrackedDayUsecase extends Fake implements AddTrackedDayUsecase {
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
}

class _FakeGetKcalGoalUsecase extends Fake implements GetKcalGoalUsecase {}

class _FakeGetMacroGoalUsecase extends Fake implements GetMacroGoalUsecase {}

class _FakeGetTrackedDayUsecase extends Fake implements GetTrackedDayUsecase {
  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async =>
      TrackedDayEntity(day: day, calorieGoal: 2200, caloriesTracked: 0);
}

class _FakeProductsRepository extends Fake implements ProductsRepository {
  int fetches = 0;

  /// Holds the answer back until the test completes it.
  Completer<MealEntity>? pending;

  @override
  Future<MealEntity> getOFFProductByBarcode(
    String barcode, {
    String? knownName,
  }) async {
    fetches++;
    return pending?.future ?? _scanned();
  }
}

/// Holds the full record from the scan or the first hydration, as the real
/// cache does by the time the editor saves.
class _FakeRemoteSearchCache extends Fake
    implements RemoteSearchCacheDataSource {
  bool empty = false;

  @override
  MealDBO? getDetailedByBarcode(String barcode) =>
      empty ? null : MealDBO.fromMealEntity(_scanned());

  @override
  Future<void> cache(MealDBO meal) async {}

  @override
  Future<void> touch(String code) async {}
}

class _FakeGetIntakeUsecase extends Fake implements GetIntakeUsecase {
  @override
  Future<List<IntakeEntity>> getDinnerIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

/// An empty stream sends the product image straight to its error widget.
class _FakeCacheManager extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => const Stream<FileResponse>.empty();
}
