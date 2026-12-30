import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/barcode_validator.dart';
import 'package:opennutritracker/core/utils/off_const.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/scanner/data/product_not_found_exception.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';

import '../../../../helpers/fake_favourites.dart';

void main() {
  group('SearchProductByBarcodeUseCase', () {
    late _FakeProductsRepository repo;
    late _FakeCustomMealDataSource customMealDataSource;
    late _FakeRemoteSearchCacheDataSource cachedOffMealDataSource;
    late FakeFavourites favourites;
    late _FakeGetConfigUsecase config;
    late SearchProductByBarcodeUseCase useCase;

    setUp(() {
      repo = _FakeProductsRepository();
      customMealDataSource = _FakeCustomMealDataSource();
      cachedOffMealDataSource = _FakeRemoteSearchCacheDataSource();
      favourites = FakeFavourites();
      config = _FakeGetConfigUsecase();
      useCase = SearchProductByBarcodeUseCase(
        repo,
        customMealDataSource,
        cachedOffMealDataSource,
        favourites.toggle,
        config,
      );
    });

    tearDown(() => favourites.dispose());

    test(
        'returns the local custom meal without hitting OFF when the barcode '
        'matches', () async {
      final localMatch = _customMealDbo(code: '1234567890123', name: 'Local');
      customMealDataSource.meals.add(localMatch);
      repo.barcodeResult = MealEntity(
        code: '1234567890123',
        name: 'OFF Result',
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: 'g',
        servingSize: null,
        nutriments: _emptyNutriments(),
        source: MealSourceEntity.off,
      );

      final result = await useCase.searchProductByBarcode('1234567890123');

      expect(result.name, 'Local');
      expect(result.source, MealSourceEntity.custom);
      expect(repo.getOFFProductByBarcodeCalls, 0,
          reason: 'OFF should not be queried when a local match exists');
    });

    test('falls back to OFF when no local match exists', () async {
      customMealDataSource.meals
          .add(_customMealDbo(code: 'other', name: 'Other'));
      repo.barcodeResult = MealEntity(
        code: 'unknown-barcode',
        name: 'OFF Result',
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: 'g',
        servingSize: null,
        nutriments: _emptyNutriments(),
        source: MealSourceEntity.off,
      );

      final result = await useCase.searchProductByBarcode('unknown-barcode');

      expect(result.name, 'OFF Result');
      expect(result.source, MealSourceEntity.off);
      expect(repo.getOFFProductByBarcodeCalls, 1);
    });

    test('ignores custom meals whose code is null', () async {
      customMealDataSource.meals.add(_customMealDbo(code: null, name: 'NoCode'));
      repo.barcodeResult = MealEntity(
        code: '1234',
        name: 'OFF Result',
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: 'g',
        servingSize: null,
        nutriments: _emptyNutriments(),
        source: MealSourceEntity.off,
      );

      final result = await useCase.searchProductByBarcode('1234');

      expect(result.source, MealSourceEntity.off);
    });

    test(
      'returns cached OFF result without hitting the network when present',
      () async {
        cachedOffMealDataSource.entries.add(_offCacheDbo(
          code: '1234',
          name: 'Cached',
        ));
        repo.barcodeResult = MealEntity(
          code: '1234',
          name: 'Fresh OFF',
          url: null,
          mealQuantity: '100',
          mealUnit: 'g',
          servingQuantity: null,
          servingUnit: 'g',
          servingSize: null,
          nutriments: _emptyNutriments(),
          source: MealSourceEntity.off,
        );

        final result = await useCase.searchProductByBarcode('1234');

        expect(result.name, 'Cached');
        expect(repo.getOFFProductByBarcodeCalls, 0);
      },
    );

    test('a 12-digit code finds what is stored under its 13-digit form', () async {
      cachedOffMealDataSource.entries.add(
        _offCacheDbo(code: '0049000006346', name: 'Cached'),
      );

      expect((await useCase.findStored('049000006346'))?.name, 'Cached');
      expect(await useCase.findStored('149000006346'), isNull);
      // Only a UPC-A code is the same code with a zero in front.
      expect(await useCase.findStored('49000006346'), isNull);
    });

    test('caches the OFF result on a successful network lookup', () async {
      repo.barcodeResult = MealEntity(
        code: '9999',
        name: 'New Product',
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: 'g',
        servingSize: null,
        nutriments: _emptyNutriments(),
        source: MealSourceEntity.off,
      );

      final result = await useCase.searchProductByBarcode('9999');

      expect(result.name, 'New Product');
      expect(cachedOffMealDataSource.writes, hasLength(1));
      expect(cachedOffMealDataSource.writes.single.code, '9999');
    });

    test(
        'a thin (search-only) cache entry does not satisfy the scan; OFF is '
        'queried for the full product', () async {
      cachedOffMealDataSource.entries.add(_offCacheDbo(
        code: '4321',
        name: 'Thin Cached',
        detailed: false,
      ));
      repo.barcodeResult = MealEntity(
        code: '4321',
        name: 'Full OFF',
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: 'g',
        servingSize: null,
        nutriments: _emptyNutriments(),
        source: MealSourceEntity.off,
      );

      final result = await useCase.searchProductByBarcode('4321');

      expect(result.name, 'Full OFF');
      expect(repo.getOFFProductByBarcodeCalls, 1);
    });

    test('custom-meal match takes priority over cached match', () async {
      customMealDataSource.meals.add(_customMealDbo(
        code: '5555',
        name: 'My Custom',
      ));
      cachedOffMealDataSource.entries.add(_offCacheDbo(
        code: '5555',
        name: 'OFF Cached',
      ));

      final result = await useCase.searchProductByBarcode('5555');

      expect(result.name, 'My Custom');
      expect(repo.getOFFProductByBarcodeCalls, 0);
    });

    test(
        'a live lookup of a starred product replaces its favourite snapshot '
        '(#1307)', () async {
      // Starred earlier; the cache entry has since expired and OFF changed
      // the product. The scan opens straight on the full record, so no
      // hydration runs on the detail page to refresh the favourite.
      favourites.add(_offMeal(code: '7777', kcal: 100));
      repo.barcodeResult = _offMeal(code: '7777', kcal: 120);

      await useCase.searchProductByBarcode('7777');

      final stored = favourites.stored(_offMeal(code: '7777'))!;
      expect(stored.nutriments.energyKcal100, 120);
      expect(stored.detailed, isTrue);
    });

    test('a live lookup stars nothing that was not starred', () async {
      repo.barcodeResult = _offMeal(code: '8888');

      await useCase.searchProductByBarcode('8888');

      expect(favourites.all, isEmpty);
    });

    test(
        'a cached lookup leaves the favourite alone: the cache is not newer '
        'than what was starred', () async {
      favourites.add(_offMeal(code: '6666', kcal: 100));
      cachedOffMealDataSource.entries
          .add(_offCacheDbo(code: '6666', name: 'Cached'));

      await useCase.searchProductByBarcode('6666');

      expect(
        favourites.stored(_offMeal(code: '6666'))!.nutriments.energyKcal100,
        100,
      );
    });

    // #946: Open Food Facts can be switched off in Settings → Food
    // databases. The user's own foods still answer a scan; nothing of OFF
    // does, the network least of all.
    group('with Open Food Facts switched off', () {
      setUp(() => config.toggles = {OFFConst.offSourceCode: false});

      test(
          'a custom food wins over the OFF product with the same barcode, '
          'and OFF is not asked', () async {
        customMealDataSource.meals
            .add(_customMealDbo(code: '4006381333931', name: 'Mine'));
        cachedOffMealDataSource.entries
            .add(_offCacheDbo(code: '4006381333931', name: 'Cached OFF'));
        repo.barcodeResult = _offMeal(code: '4006381333931');

        final result = await useCase.searchProductByBarcode('4006381333931');

        expect(result.name, 'Mine');
        expect(result.source, MealSourceEntity.custom);
        expect(repo.getOFFProductByBarcodeCalls, 0);
      });

      test(
          'a barcode only OFF knows is not found, with the reason, and OFF '
          'is not asked', () async {
        repo.barcodeResult = _offMeal(code: '5000159407236');

        await expectLater(
          useCase.searchProductByBarcode('5000159407236'),
          throwsA(isA<OffDisabledException>()),
        );
        expect(repo.getOFFProductByBarcodeCalls, 0);
        expect(cachedOffMealDataSource.writes, isEmpty);
      });

      test('a product cached from an earlier OFF scan is not used either',
          () async {
        cachedOffMealDataSource.entries
            .add(_offCacheDbo(code: '7777', name: 'Cached OFF'));

        await expectLater(
          useCase.searchProductByBarcode('7777'),
          throwsA(isA<OffDisabledException>()),
        );
        expect(repo.getOFFProductByBarcodeCalls, 0);
      });

      test('the list of kept barcodes gets own foods, not cached products',
          () async {
        customMealDataSource.meals.add(_customMealDbo(code: '1', name: 'Mine'));
        cachedOffMealDataSource.entries
            .add(_offCacheDbo(code: '2', name: 'Cached OFF'));

        expect((await useCase.findStored('1'))?.name, 'Mine');
        expect(await useCase.findStored('2'), isNull);
      });

      test('the not-found reason is still a ProductNotFoundException', () {
        // Callers that only know "not found" (the shared-meal importer)
        // keep treating it as one.
        expect(OffDisabledException(), isA<ProductNotFoundException>());
      });
    });

    test('OFF switched on explicitly behaves as before: live lookup',
        () async {
      config.toggles = {OFFConst.offSourceCode: true};
      repo.barcodeResult = _offMeal(code: '8888');

      final result = await useCase.searchProductByBarcode('8888');

      expect(result.code, '8888');
      expect(repo.getOFFProductByBarcodeCalls, 1);
    });
  });
}

MealEntity _offMeal({required String code, double kcal = 0}) => MealEntity(
      code: code,
      name: 'OFF $code',
      url: null,
      mealQuantity: '100',
      mealUnit: 'g',
      servingQuantity: 30,
      servingUnit: 'g',
      servingSize: null,
      nutriments: MealNutrimentsEntity(
        energyKcal100: kcal,
        carbohydrates100: null,
        fat100: null,
        proteins100: null,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      ),
      source: MealSourceEntity.off,
      detailed: true,
    );

MealDBO _offCacheDbo({
  required String code,
  required String name,
  bool detailed = true,
}) =>
    MealDBO(
      code: code,
      name: name,
      brands: null,
      thumbnailImageUrl: null,
      mainImageUrl: null,
      url: null,
      mealQuantity: '100',
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: 'g',
      servingSize: null,
      detailed: detailed,
      source: MealSourceDBO.off,
      nutriments: MealNutrimentsDBO(
        energyKcal100: 0,
        carbohydrates100: null,
        fat100: null,
        proteins100: null,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      ),
    );

class _FakeCustomMealDataSource implements CustomMealDataSource {
  final List<MealDBO> meals = [];

  @override
  List<MealDBO> getAllCustomMeals() => meals;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}


class _FakeRemoteSearchCacheDataSource implements RemoteSearchCacheDataSource {
  final List<MealDBO> entries = [];
  final List<MealDBO> writes = [];
  final List<String> touched = [];

  @override
  List<MealDBO> getAll() => entries;

  @override
  MealDBO? getByBarcode(String barcode) {
    for (final m in entries) {
      if (m.code == barcode) return m;
    }
    return null;
  }

  @override
  MealDBO? getDetailedByBarcode(String barcode) {
    for (final m in entries) {
      final code = m.code;
      if (code == null || !(m.detailed ?? false)) continue;
      if (barcodeKey(code) == barcodeKey(barcode)) return m;
    }
    return null;
  }

  @override
  Future<void> cache(MealDBO meal) async {
    writes.add(meal);
    entries.add(meal);
  }

  @override
  Future<void> touch(String code) async {
    touched.add(code);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeProductsRepository implements ProductsRepository {
  MealEntity? barcodeResult;
  int getOFFProductByBarcodeCalls = 0;

  @override
  Future<MealEntity> getOFFProductByBarcode(
    String barcode, {
    String? knownName,
  }) async {
    getOFFProductByBarcodeCalls++;
    return barcodeResult!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

MealDBO _customMealDbo({required String? code, required String name}) {
  return MealDBO(
    code: code,
    name: name,
    brands: null,
    thumbnailImageUrl: null,
    mainImageUrl: null,
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: 'g',
    servingSize: null,
    source: MealSourceDBO.custom,
    nutriments: MealNutrimentsDBO(
      energyKcal100: 0,
      carbohydrates100: null,
      fat100: null,
      proteins100: null,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
  );
}

MealNutrimentsEntity _emptyNutriments() => const MealNutrimentsEntity(
      energyKcal100: 0,
      carbohydrates100: null,
      fat100: null,
      proteins100: null,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    );


class _FakeGetConfigUsecase implements GetConfigUsecase {
  /// Empty is what a user who never opened Food databases has stored.
  Map<String, bool> toggles = const <String, bool>{};

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
        true,
        true,
        false,
        AppThemeEntity.system,
        foodSourceToggles: toggles,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
