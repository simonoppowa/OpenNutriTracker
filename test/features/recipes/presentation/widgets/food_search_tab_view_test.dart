import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/data/basic_foods/basic_food_catalogue.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/food_tile_grid.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/food_search_tab_view.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/fake_favourites.dart';
import '../../../../helpers/test_l10n.dart';

MealEntity _meal(
  String name, {
  MealSourceEntity source = MealSourceEntity.custom,
  double? kcal100 = 200,
  String? code,
  bool detailed = false,
}) => MealEntity(
  code: code ?? name,
  name: name,
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: kcal100 == null
      ? MealNutrimentsEntity.empty()
      : MealNutrimentsEntity(
          energyKcal100: kcal100,
          carbohydrates100: 10,
          fat100: 5,
          proteins100: 3,
          sugars100: null,
          saturatedFat100: null,
          fiber100: null,
        ),
  source: source,
  detailed: detailed,
);

class _FakeConfig implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeIntakes implements GetIntakeUsecase {
  final List<MealEntity> recent;

  _FakeIntakes(this.recent);

  @override
  Future<List<IntakeEntity>> getRecentIntake() async => [
    for (final meal in recent)
      IntakeEntity(
        id: meal.name!,
        unit: 'g',
        amount: 100,
        type: IntakeTypeEntity.breakfast,
        meal: meal,
        dateTime: DateTime(2026, 11, 1),
      ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeSearch implements SearchProductsUseCase {
  List<MealEntity> products = const [];

  @override
  Future<SearchProductsResult> searchOFFProductsByString(
    String searchString, {
    bool skipRemote = false,
  }) async => SearchProductsResult(meals: products, remoteSourceEmpty: false);

  @override
  Future<SearchProductsResult> searchFDCFoodByString(
    String searchString, {
    bool skipRemote = false,
    bool forResolution = false,
  }) async => const SearchProductsResult(meals: [], remoteSourceEmpty: true);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeCache extends Fake implements RemoteSearchCacheDataSource {
  @override
  MealDBO? getDetailedByBarcode(String barcode) => null;

  @override
  Future<void> cache(MealDBO meal) async {}
}

/// The v2 product lookup behind a thin search hit.
class _FakeProducts extends Fake implements ProductsRepository {
  MealEntity? full;
  var lookups = 0;

  @override
  Future<MealEntity> getOFFProductByBarcode(
    String barcode, {
    String? knownName,
  }) async {
    lookups++;
    final meal = full;
    if (meal == null) throw StateError('offline');
    return meal;
  }
}

class _StringBundle extends CachingAssetBundle {
  final String content;

  _StringBundle(this.content);

  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(utf8.encode(content));

  @override
  Future<String> loadString(String key, {bool cache = true}) async => content;
}

const _eggJson = '''
{"foods": [{
  "bls": "E111100",
  "names": {"de": "Hühnerei, gesamt, roh", "en": "Chicken egg, whole, raw"},
  "terms": {"de": ["ei", "eier"], "en": ["egg", "eggs"]},
  "unit": "g",
  "nutriments": {"kcal": 137, "proteins": 12.9, "fat": 9.3, "carbohydrates": 0.7}
}]}
''';

final getIt = GetIt.instance;
late _FakeSearch _search;
late _FakeProducts _products;
FakeFavourites? _favourites;

Future<void> _register({List<MealEntity> recent = const []}) async {
  await getIt.reset();
  final config = _FakeConfig();
  _search = _FakeSearch();
  _products = _FakeProducts();
  getIt.registerFactory<ProductsBloc>(() => ProductsBloc(_search, config));
  getIt.registerFactory<FoodBloc>(() => FoodBloc(_search, config));
  getIt.registerFactory<RecentMealBloc>(
    () => RecentMealBloc(_FakeIntakes(recent), config),
  );
  await _favourites?.dispose();
  final favourites = _favourites = FakeFavourites();
  getIt.registerFactory<FavouriteMealBloc>(
    () => FavouriteMealBloc(favourites.get, config),
  );
  getIt.registerFactory<FavouriteToggleBloc>(
    () => FavouriteToggleBloc(favourites.get, favourites.toggle),
  );
  getIt.registerSingleton<RemoteSearchCacheDataSource>(_FakeCache());
  getIt.registerSingleton<ProductsRepository>(_products);
  getIt.registerLazySingleton<BasicFoodCatalogue>(
    () => BasicFoodCatalogue(bundle: _StringBundle(_eggJson)),
  );
}

Future<void> _pump(WidgetTester tester, List<MealEntity> picked) async {
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(usesKilojoules: false),
      child: MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: Scaffold(body: FoodSearchTabView(onMealSelected: picked.add)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _searchFor(WidgetTester tester, String query) async {
  await tester.enterText(find.byType(TextField), query);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  // Past the debounce the typing started, so no timer outlives the test.
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

Finder _tile(String name) => find
    .ancestor(
      of: find.textContaining(name, findRichText: true),
      matching: find.byType(FoodTile),
    )
    .first;

void main() {
  tearDown(() async => getIt.reset());

  testWidgets('Recent shows as tiles, and a tap picks the food', (
    tester,
  ) async {
    await _register(recent: [_meal('Butter')]);
    final picked = <MealEntity>[];
    await _pump(tester, picked);

    expect(
      find.bySemanticsIdentifier('recipe-ingredient-recent-list'),
      findsOneWidget,
    );
    await tester.tap(_tile('Butter'));
    await tester.pump();

    expect(picked.single.name, 'Butter');
  });

  testWidgets('typing puts the bundled basic food ahead of products', (
    tester,
  ) async {
    await _register();
    _search.products = [_meal('Eggs free range', source: MealSourceEntity.off)];
    final picked = <MealEntity>[];
    await _pump(tester, picked);

    await _searchFor(tester, 'eggs');

    final basic = tester.getTopLeft(_tile('Chicken egg'));
    final product = tester.getTopLeft(_tile('Eggs free range'));
    expect(
      basic.dy < product.dy ||
          (basic.dy == product.dy && basic.dx < product.dx),
      isTrue,
    );
    await tester.tap(_tile('Chicken egg'));
    await tester.pump();
    expect(picked.single.isBasicFood, isTrue);
  });

  testWidgets('a thin Open Food Facts hit is picked as its full record', (
    tester,
  ) async {
    await _register();
    _search.products = [
      _meal('Granola', source: MealSourceEntity.off, kcal100: null),
    ];
    _products.full = _meal(
      'Granola',
      source: MealSourceEntity.off,
      kcal100: 450,
      detailed: true,
    );
    final picked = <MealEntity>[];
    await _pump(tester, picked);

    await _searchFor(tester, 'granola');
    await tester.tap(_tile('Granola'));
    await tester.pumpAndSettle();

    expect(_products.lookups, 1);
    expect(picked.single.nutriments.energyKcal100, 450);
  });

  testWidgets('a hit still without energy is not picked, and says why', (
    tester,
  ) async {
    await _register();
    _search.products = [
      _meal('Granola', source: MealSourceEntity.off, kcal100: null),
    ];
    final picked = <MealEntity>[];
    await _pump(tester, picked);

    await _searchFor(tester, 'granola');
    await tester.tap(_tile('Granola'));
    await tester.pumpAndSettle();

    expect(picked, isEmpty);
    expect(
      find.text(l10nEn.missingProductInfoFields(l10nEn.energyLabel)),
      findsOneWidget,
    );
  });
}
