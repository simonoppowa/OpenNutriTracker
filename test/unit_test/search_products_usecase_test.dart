import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_portion_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';

class _FakeProductsRepository implements ProductsRepository {
  final Map<String, List<MealEntity>> offResults = {};
  final Map<String, List<MealEntity>> fdcResults = {};

  /// Search strings whose remote call should throw (simulates rate-limit /
  /// network failure / 5xx).
  final Set<String> offThrowOn = {};
  final Set<String> fdcThrowOn = {};

  /// What the last FDC search asked for: the resolver's page or the Food
  /// tab's (#1164, #1190).
  bool? lastForResolution;

  @override
  Future<List<MealEntity>> getOFFProductsByString(String searchString) async {
    if (offThrowOn.contains(searchString)) {
      throw Exception('OFF HTTP 429');
    }
    return offResults[searchString] ?? const [];
  }

  @override
  Future<List<MealEntity>> getSupabaseFoodsByString(
    String searchString, {
    bool forResolution = false,
  }) async {
    lastForResolution = forResolution;
    if (fdcThrowOn.contains(searchString)) {
      throw Exception('FDC HTTP 429');
    }
    return fdcResults[searchString] ?? const [];
  }

  // Other ProductsRepository methods aren't exercised here — throw via
  // noSuchMethod if anything unexpectedly hits them.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected call: ${invocation.memberName}',
    );
  }
}

class _FakeGetIntakeUsecase implements GetIntakeUsecase {
  List<IntakeEntity> recentIntake = const [];
  int recentIntakeCallCount = 0;

  @override
  Future<List<IntakeEntity>> getRecentIntakeIncludingHidden() async {
    recentIntakeCallCount++;
    return recentIntake;
  }

  // Stub everything else — only getRecentIntakeIncludingHidden is exercised here.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected call: ${invocation.memberName}',
    );
  }
}

class _FakeGetConfigUsecase implements GetConfigUsecase {
  /// Per-source enable flags mirrored from ConfigEntity.foodSourceToggles;
  /// empty means everything enabled (the default for real users too).
  Map<String, bool> foodSourceToggles = const <String, bool>{};

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
        true,
        true,
        false,
        AppThemeEntity.system,
        foodSourceToggles: foodSourceToggles,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeCustomMealDataSource implements CustomMealDataSource {
  final List<MealDBO> meals = [];

  @override
  List<MealDBO> getAllCustomMeals() => meals;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeRecipeDataSource implements RecipeDataSource {
  final List<RecipeDBO> recipes = [];

  @override
  List<RecipeDBO> getAllRecipes() => recipes;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeRemoteSearchCacheDataSource implements RemoteSearchCacheDataSource {
  final List<MealDBO> meals = [];
  final List<MealDBO> cached = [];
  final List<String> touched = [];

  /// Per-key timestamps. Tests that care about ordering should set this
  /// explicitly via [setTimestamp]; otherwise [cache] sets to a synthetic
  /// monotonic counter so insertion-order matches touch-order.
  final Map<String, int> timestamps = {};
  int _nextTs = 0;

  void setTimestamp(String key, int ts) => timestamps[key] = ts;

  @override
  List<MealDBO> getAll() => meals;

  @override
  List<MealDBO> getAllByMostRecentlyTouched() {
    final entries = List<MealDBO>.of(meals);
    entries.sort((a, b) {
      final aTs = timestamps[a.code ?? a.name ?? ''] ?? 0;
      final bTs = timestamps[b.code ?? b.name ?? ''] ?? 0;
      return bTs.compareTo(aTs);
    });
    return entries;
  }

  @override
  Future<void> cache(MealDBO meal) async {
    cached.add(meal);
    meals.add(meal);
    final key = meal.code ?? meal.name;
    if (key != null) {
      timestamps[key] = ++_nextTs;
    }
  }

  @override
  Future<void> cacheAll(Iterable<MealDBO> incoming) async {
    for (final m in incoming) {
      await cache(m);
    }
  }

  @override
  Future<void> cacheFromSearch(Iterable<MealDBO> incoming) async {
    for (final m in incoming) {
      final key = m.code ?? m.name;
      final existingIndex = meals.indexWhere(
          (e) => e.code == m.code || (m.code == null && e.name == m.name));
      if (existingIndex >= 0) {
        // Refresh data, preserve existing timestamp — but, as the real
        // class does, never let a thin search result overwrite a full one.
        final wouldDowngrade = (meals[existingIndex].detailed ?? false) &&
            !(m.detailed ?? false);
        if (!wouldDowngrade) {
          meals[existingIndex] = m;
        }
        cached.add(m);
      } else {
        meals.add(m);
        cached.add(m);
        if (key != null) {
          timestamps[key] = ++_nextTs;
        }
      }
    }
  }

  @override
  MealDBO? getByBarcode(String barcode) =>
      meals.where((m) => m.code == barcode).firstOrNull;

  @override
  Future<void> touch(String code) async {
    touched.add(code);
    timestamps[code] = ++_nextTs;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

void main() {
  group('SearchProductsUseCase', () {
    late _FakeProductsRepository productsRepository;
    late _FakeGetIntakeUsecase getIntakeUsecase;
    late _FakeCustomMealDataSource customMealDataSource;
    late _FakeRemoteSearchCacheDataSource cachedOffMealDataSource;
    late _FakeRecipeDataSource recipeDataSource;
    late _FakeGetConfigUsecase getConfigUsecase;
    late SearchProductsUseCase useCase;

    setUp(() {
      productsRepository = _FakeProductsRepository();
      getIntakeUsecase = _FakeGetIntakeUsecase();
      customMealDataSource = _FakeCustomMealDataSource();
      cachedOffMealDataSource = _FakeRemoteSearchCacheDataSource();
      recipeDataSource = _FakeRecipeDataSource();
      getConfigUsecase = _FakeGetConfigUsecase();
      useCase = SearchProductsUseCase(
        productsRepository,
        getIntakeUsecase,
        customMealDataSource,
        cachedOffMealDataSource,
        recipeDataSource,
        getConfigUsecase,
      );
    });

    test('prepends matching custom meals for OFF search', () async {
      final customMatch = _meal(
          code: 'custom-1', name: 'Tofu Bowl', source: MealSourceEntity.custom);
      final customNoMatch = _meal(
          code: 'custom-2',
          name: 'Lentil Soup',
          source: MealSourceEntity.custom);
      final offMatchFromHistory = _meal(
          code: 'off-history',
          name: 'Tofu Snack',
          source: MealSourceEntity.off);
      final offApiResult = _meal(
          code: 'off-api', name: 'Tofu Product', source: MealSourceEntity.off);

      productsRepository.offResults['tofu'] = [offApiResult];
      getIntakeUsecase.recentIntake = [
        _intake('i1', customNoMatch),
        _intake('i2', offMatchFromHistory),
        _intake('i3', customMatch),
      ];

      final result = await useCase.searchOFFProductsByString('tofu');

      expect(result.meals, [customMatch, offApiResult]);
      expect(result.remoteSourceEmpty, isFalse);
    });

    test('deduplicates repeated custom meals for FDC search', () async {
      final customMatch = _meal(
          code: 'custom-apple',
          name: 'Apple Mix',
          source: MealSourceEntity.custom);
      final fdcApiResult = _meal(
          code: 'fdc-api',
          name: 'Apple Nutrition',
          source: MealSourceEntity.fdc);

      productsRepository.fdcResults['apple'] = [fdcApiResult];
      getIntakeUsecase.recentIntake = [
        _intake('i1', customMatch),
        _intake('i2', customMatch),
      ];

      final result = await useCase.searchFDCFoodByString('apple');

      expect(result.meals, [customMatch, fdcApiResult]);
      expect(result.remoteSourceEmpty, isFalse);
    });

    test('does not query recent intake for blank search strings', () async {
      final offApiResult = _meal(
          code: 'off-api', name: 'Any Product', source: MealSourceEntity.off);

      productsRepository.offResults['   '] = [offApiResult];

      final result = await useCase.searchOFFProductsByString('   ');

      expect(result.meals, [offApiResult]);
      expect(getIntakeUsecase.recentIntakeCallCount, 0);
    });

    test('matches custom meals by brand case-insensitively', () async {
      final customBrandMatch = MealEntity(
          code: 'custom-brand',
          name: 'Snack',
          brands: 'Almond Co',
          thumbnailImageUrl: null,
          mainImageUrl: null,
          url: null,
          mealQuantity: null,
          mealUnit: 'g',
          servingQuantity: null,
          servingUnit: 'g',
          servingSize: null,
          nutriments: MealNutrimentsEntity.empty(),
          source: MealSourceEntity.custom);
      final fdcApiResult = _meal(
          code: 'fdc-api',
          name: 'Almond Product',
          source: MealSourceEntity.fdc);

      productsRepository.fdcResults['ALMOND'] = [fdcApiResult];
      getIntakeUsecase.recentIntake = [_intake('i1', customBrandMatch)];

      final result = await useCase.searchFDCFoodByString('ALMOND');

      expect(result.meals, [customBrandMatch, fdcApiResult]);
      expect(result.remoteSourceEmpty, isFalse);
    });

    test('deduplicates custom meals when code is missing by fallback name key',
        () async {
      final customNoCode = MealEntity(
          code: null,
          name: 'Peanut Butter',
          brands: null,
          thumbnailImageUrl: null,
          mainImageUrl: null,
          url: null,
          mealQuantity: null,
          mealUnit: 'g',
          servingQuantity: null,
          servingUnit: 'g',
          servingSize: null,
          nutriments: MealNutrimentsEntity.empty(),
          source: MealSourceEntity.custom);
      final offApiResult = _meal(
          code: 'off-api',
          name: 'Peanut Product',
          source: MealSourceEntity.off);

      productsRepository.offResults['peanut'] = [offApiResult];
      getIntakeUsecase.recentIntake = [
        _intake('i1', customNoCode),
        _intake('i2', customNoCode),
      ];

      final result = await useCase.searchOFFProductsByString('peanut');

      expect(result.meals, [customNoCode, offApiResult]);
      expect(result.remoteSourceEmpty, isFalse);
    });

    test(
      'returns custom meals + remoteSourceEmpty=true when OFF rate-limits',
      () async {
        final customMatch = _meal(
            code: 'custom-tofu',
            name: 'Tofu Bowl',
            source: MealSourceEntity.custom);

        productsRepository.offThrowOn.add('tofu');
        getIntakeUsecase.recentIntake = [_intake('i1', customMatch)];

        final result = await useCase.searchOFFProductsByString('tofu');

        expect(result.meals, [customMatch]);
        expect(result.remoteSourceEmpty, isTrue);
        expect(result.remoteSourceFailed, isTrue);
      },
    );

    test(
      'returns custom meals + remoteSourceEmpty=true when FDC rate-limits',
      () async {
        final customMatch = _meal(
            code: 'custom-apple',
            name: 'Apple Mix',
            source: MealSourceEntity.custom);

        productsRepository.fdcThrowOn.add('apple');
        getIntakeUsecase.recentIntake = [_intake('i1', customMatch)];

        final result = await useCase.searchFDCFoodByString('apple');

        expect(result.meals, [customMatch]);
        expect(result.remoteSourceEmpty, isTrue);
        expect(result.remoteSourceFailed, isTrue);
      },
    );

    test(
      'returns empty meals + remoteSourceEmpty=true when remote fails and no '
      'custom meals match',
      () async {
        productsRepository.offThrowOn.add('xyzzy');
        getIntakeUsecase.recentIntake = const [];

        final result = await useCase.searchOFFProductsByString('xyzzy');

        expect(result.meals, isEmpty);
        expect(result.remoteSourceEmpty, isTrue);
        expect(result.remoteSourceFailed, isTrue);
      },
    );

    test(
      'remoteSourceEmpty=true when remote returns an empty list (not just on '
      'failure)',
      () async {
        final customMatch = _meal(
            code: 'custom-tofu',
            name: 'Tofu Bowl',
            source: MealSourceEntity.custom);

        // No offResults entry for 'tofu' → fake returns []
        getIntakeUsecase.recentIntake = [_intake('i1', customMatch)];

        final result = await useCase.searchOFFProductsByString('tofu');

        expect(result.meals, [customMatch]);
        expect(result.remoteSourceEmpty, isTrue);
        // A genuine zero-row answer is not a provider failure: the "All"
        // view must keep the two apart.
        expect(result.remoteSourceFailed, isFalse);
      },
    );

    test(
      'surfaces custom meals from the box even when never logged as intake '
      '(regression: CSV-imported meals must appear in search before being '
      'logged for the first time)',
      () async {
        // Imported via CSV — sits in the custom-meal box, never logged.
        customMealDataSource.meals.add(_customMealDbo(
          code: 'custom-banana',
          name: 'Banana',
        ));
        // Intake history is empty (e.g. fresh app or airplane mode).
        getIntakeUsecase.recentIntake = const [];
        // Remote unavailable too — covers the airplane-mode case explicitly.
        productsRepository.offThrowOn.add('banana');

        final result = await useCase.searchOFFProductsByString('banana');

        expect(result.meals, hasLength(1));
        expect(result.meals.single.name, 'Banana');
        expect(result.meals.single.source, MealSourceEntity.custom);
        expect(result.remoteSourceEmpty, isTrue);
      },
    );

    test(
      'deduplicates a custom meal that appears in both the box and intake '
      'history',
      () async {
        final inBoth = _meal(
            code: 'shared-1',
            name: 'Tofu Bowl',
            source: MealSourceEntity.custom);
        customMealDataSource.meals.add(_customMealDbo(
          code: 'shared-1',
          name: 'Tofu Bowl',
        ));
        getIntakeUsecase.recentIntake = [_intake('i1', inBoth)];

        final result = await useCase.searchOFFProductsByString('tofu');

        expect(result.meals, hasLength(1));
        expect(result.meals.single.code, 'shared-1');
      },
    );

    // Cache: read-side
    test(
      'surfaces cached OFF results when the remote source is empty',
      () async {
        cachedOffMealDataSource.meals.add(_offCacheDbo(
          code: 'off-cached-1',
          name: 'Cached Banana',
        ));
        // No remote results, no failure.
        productsRepository.offResults['banana'] = const [];

        final result = await useCase.searchOFFProductsByString('banana');

        expect(result.meals, hasLength(1));
        expect(result.meals.single.name, 'Cached Banana');
        expect(result.meals.single.source, MealSourceEntity.off);
        expect(result.remoteSourceEmpty, isTrue);
      },
    );

    test(
      'surfaces cached OFF results in airplane mode (remote throws)',
      () async {
        cachedOffMealDataSource.meals.add(_offCacheDbo(
          code: 'off-cached-1',
          name: 'Cached Banana',
        ));
        productsRepository.offThrowOn.add('banana');

        final result = await useCase.searchOFFProductsByString('banana');

        expect(result.meals.map((m) => m.name), contains('Cached Banana'));
        expect(result.remoteSourceEmpty, isTrue);
      },
    );

    test('finds a cached food whatever the number of spaces typed', () async {
      cachedOffMealDataSource.meals.add(_offCacheDbo(
        code: 'off-cached-1',
        name: 'Cached Banana',
      ));

      final result =
          await useCase.searchOFFProductsByString('cached  banana ');

      expect(result.meals.map((m) => m.name), ['Cached Banana']);
    });

    test(
      'deduplicates cached + remote entries with the same code (only one '
      'entry surfaces)',
      () async {
        cachedOffMealDataSource.meals.add(_offCacheDbo(
          code: 'off-1',
          name: 'Tofu',
        ));
        productsRepository.offResults['tofu'] = [
          _meal(
              code: 'off-1',
              name: 'Tofu Fresh Name',
              source: MealSourceEntity.off),
        ];

        final result = await useCase.searchOFFProductsByString('tofu');

        // Single entry, identified by code (dedup worked). The entity
        // surfaced is the fresh one, standing in the cached entry's slot:
        // cacheFromSearch has just refreshed the cache from the same page,
        // so the two agree on everything the cache can hold, and the user
        // sees the freshest information.
        expect(result.meals, hasLength(1));
        expect(result.meals.single.code, 'off-1');
        expect(result.meals.single.name, 'Tofu Fresh Name');
      },
    );

    // What the cache cannot hold. `MealDBO` has no column for a backend
    // record's portions or for its verified-label flag, so a cached copy is
    // the fresh record with those gone — and, the page being cached before
    // the cache is read, the copy is what every search used to surface for
    // every record the page returned. The resolver scores portions (#1164)
    // and offers them for picking (#968), and saw none on that path.
    test(
      'a backend record the fresh page returned surfaces as the fresh '
      'entity, in the page\'s position',
      () async {
        // Two records already cached from an earlier search, cheese the
        // more recently touched; the fresh page lists them the other way
        // round, each with the portions the cache cannot keep. Neither is
        // logged, so the page's order stands (#1473).
        cachedOffMealDataSource.meals.addAll([
          _fdcCacheDbo(code: 'fdc-egg', name: 'Egg, whole, raw'),
          _fdcCacheDbo(code: 'fdc-cheese', name: 'Cheese, cheddar'),
        ]);
        cachedOffMealDataSource.setTimestamp('fdc-egg', 100);
        cachedOffMealDataSource.setTimestamp('fdc-cheese', 999);
        productsRepository.fdcResults['e'] = [
          _meal(
            code: 'fdc-egg',
            name: 'Egg, whole, raw',
            source: MealSourceEntity.fdc,
            portions: const [
              MealPortionEntity(
                label: '1 egg',
                gramWeight: 50,
                localized: false,
              ),
              MealPortionEntity(
                label: '1 cup',
                gramWeight: 245,
                localized: false,
              ),
            ],
          ),
          _meal(
            code: 'fdc-cheese',
            name: 'Cheese, cheddar',
            source: MealSourceEntity.fdc,
            portions: const [
              MealPortionEntity(
                label: '1 slice',
                gramWeight: 28,
                localized: false,
              ),
            ],
          ),
        ];

        final result = await useCase.searchFDCFoodByString('e');

        // The page's order, the page's data.
        expect(result.meals.map((m) => m.code), ['fdc-egg', 'fdc-cheese']);
        expect(result.meals[0].portions, hasLength(2));
        expect(result.meals[0].scoringName, 'Egg');
        expect(result.meals[1].portions, hasLength(1));
      },
    );

    test(
      'a backend record held only in the cache derives its title from its '
      'name and has no portions',
      () async {
        // Cached from an earlier search, not in this page: the cache has
        // the name, which the title is read off; nothing has the portions.
        cachedOffMealDataSource.meals.add(MealDBO.fromMealEntity(_meal(
          code: 'fdc-egg',
          name: 'Egg, whole, raw',
          source: MealSourceEntity.fdc,
          portions: const [
            MealPortionEntity(label: '1 egg', gramWeight: 50, localized: false),
          ],
        )));
        productsRepository.fdcResults['egg'] = [
          _meal(
            code: 'fdc-egg-creamed',
            name: 'Egg, creamed',
            source: MealSourceEntity.fdc,
          ),
        ];

        final result = await useCase.searchFDCFoodByString('egg');

        final cached = result.meals.singleWhere((m) => m.code == 'fdc-egg');
        expect(cached.name, 'Egg, whole, raw');
        expect(cached.scoringName, 'Egg');
        expect(cached.portions, isEmpty);
      },
    );

    test(
      'a hydrated OFF product is not replaced by its thin search copy',
      () async {
        // The one downgrade cacheFromSearch refuses: the cache keeps the
        // full record, and so does the list.
        cachedOffMealDataSource.meals.add(_offCacheDbo(
          code: 'off-1',
          name: 'Tofu',
          detailed: true,
        ));
        productsRepository.offResults['tofu'] = [
          _meal(code: 'off-1', name: 'Tofu', source: MealSourceEntity.off),
        ];

        final result = await useCase.searchOFFProductsByString('tofu');

        expect(result.meals.single.code, 'off-1');
        expect(result.meals.single.detailed, isTrue);
      },
    );

    // Cache write-side: search results ARE cached. The 90-day TTL handles
    // unbounded growth — entries the user never selects age out, while
    // selected items have their timestamp refreshed and stay.
    test('successful OFF search results are written to the cache', () async {
      productsRepository.offResults['tofu'] = [
        _meal(code: 'off-1', name: 'Tofu A', source: MealSourceEntity.off),
        _meal(code: 'off-2', name: 'Tofu B', source: MealSourceEntity.off),
      ];

      await useCase.searchOFFProductsByString('tofu');

      expect(cachedOffMealDataSource.cached.map((m) => m.code).toList(),
          ['off-1', 'off-2']);
    });

    test('successful FDC search results are written to the cache', () async {
      productsRepository.fdcResults['apple'] = [
        _meal(code: 'fdc-1', name: 'Apple', source: MealSourceEntity.fdc),
      ];

      await useCase.searchFDCFoodByString('apple');

      expect(cachedOffMealDataSource.cached, hasLength(1));
      expect(cachedOffMealDataSource.cached.single.code, 'fdc-1');
    });

    test('an FDC search is the Food tab\'s unless it says otherwise', () async {
      // The data source cuts the backend's hundred rows to twenty, and
      // reads each row's `has_portion` only for the resolver's page (#1190)
      // — the Food tab's plain search is cut without it (#1164). The Food
      // tab calls with the default; the resolver says so.
      await useCase.searchFDCFoodByString('apple');
      expect(productsRepository.lastForResolution, isFalse);

      await useCase.searchFDCFoodByString('apple', forResolution: true);
      expect(productsRepository.lastForResolution, isTrue);

      // A skipped remote asks nothing of the repository either way.
      productsRepository.lastForResolution = null;
      await useCase.searchFDCFoodByString('a', skipRemote: true);
      expect(productsRepository.lastForResolution, isNull);
    });

    test(
        'cached entries from a disabled food source are hidden from FDC '
        'search results; entries without a backendSource stay visible',
        () async {
      await cachedOffMealDataSource.cache(MealDBO.fromMealEntity(_meal(
        code: 'bls-1',
        name: 'Apfel roh',
        source: MealSourceEntity.fdc,
        backendSource: 'bls',
      )));
      await cachedOffMealDataSource.cache(MealDBO.fromMealEntity(_meal(
        code: 'fdc-legacy',
        name: 'Apfel legacy',
        source: MealSourceEntity.fdc,
      )));
      productsRepository.fdcResults['apfel'] = const [];
      getConfigUsecase.foodSourceToggles = {'bls': false};

      final result = await useCase.searchFDCFoodByString('apfel');

      expect(result.meals.map((m) => m.code), ['fdc-legacy']);
    });

    test('empty remote results do NOT write to the cache', () async {
      productsRepository.offResults['nothing'] = const [];

      await useCase.searchOFFProductsByString('nothing');

      expect(cachedOffMealDataSource.cached, isEmpty);
    });

    test('failing remote calls do NOT write to the cache', () async {
      productsRepository.offThrowOn.add('boom');

      await useCase.searchOFFProductsByString('boom');

      expect(cachedOffMealDataSource.cached, isEmpty);
    });

    test(
      'a re-search does NOT reset timestamps of items already in the cache '
      '(regression: previously, bulk-caching wiped the timestamp of a just-'
      'logged item, breaking the promote-recent ordering)',
      () async {
        // User logged both, banana-b more recently, so its timestamp is
        // high. Logged records go above the page in the cache's order;
        // unlogged ones take the page's (#1473).
        cachedOffMealDataSource.meals.addAll([
          _offCacheDbo(code: 'banana-a', name: 'Banana A'),
          _offCacheDbo(code: 'banana-b', name: 'Banana B'),
        ]);
        cachedOffMealDataSource.setTimestamp('banana-a', 100);
        cachedOffMealDataSource.setTimestamp('banana-b', 999);
        getIntakeUsecase.recentIntake = [
          _intake(
              'i-b',
              _meal(
                  code: 'banana-b',
                  name: 'Banana B',
                  source: MealSourceEntity.off)),
          _intake(
              'i-a',
              _meal(
                  code: 'banana-a',
                  name: 'Banana A',
                  source: MealSourceEntity.off)),
        ];

        // Now the user searches "banana" again. Remote returns the same
        // products. cacheFromSearch must NOT reset banana-b's high
        // timestamp — it should stay at the top of the cached list.
        productsRepository.offResults['banana'] = [
          _meal(code: 'banana-a', name: 'Banana A', source: MealSourceEntity.off),
          _meal(code: 'banana-b', name: 'Banana B', source: MealSourceEntity.off),
        ];

        final result = await useCase.searchOFFProductsByString('banana');

        expect(result.meals.first.code, 'banana-b',
            reason:
                'banana-b should still rank first because its timestamp '
                'was not reset by the new search');
      },
    );

    test(
      'recently-touched cached entry sorts above other cached entries '
      '(simulates the user logging a specific result and seeing it at the '
      'top of the same search next time)',
      () async {
        // Three banana variants in the cache from a previous bulk-search.
        cachedOffMealDataSource.meals.addAll([
          _offCacheDbo(code: 'banana-a', name: 'Banana A'),
          _offCacheDbo(code: 'banana-b', name: 'Banana B'),
          _offCacheDbo(code: 'banana-c', name: 'Banana C'),
        ]);
        // All bulk-cached at the same epoch; user then explicitly logged
        // banana-b later (touch fires with a higher timestamp).
        cachedOffMealDataSource.setTimestamp('banana-a', 100);
        cachedOffMealDataSource.setTimestamp('banana-b', 999);
        cachedOffMealDataSource.setTimestamp('banana-c', 100);

        // Remote returns nothing different — keeps the test focused on
        // ordering of the cached entries.
        productsRepository.offResults['banana'] = const [];

        final result = await useCase.searchOFFProductsByString('banana');

        // banana-b (the user-selected one) should be first.
        expect(result.meals.map((m) => m.code).toList(),
            ['banana-b', 'banana-a', 'banana-c']);
      },
    );

    // The cache box holds both OFF and FDC entries. Each tab must only
    // surface cached entries from its own source, otherwise a prior search
    // on one tab leaks results into the other (e.g. branded OFF products
    // appearing in the FDC "Food" tab).
    test(
      'cached OFF product does not leak into the FDC search',
      () async {
        cachedOffMealDataSource.meals.add(
          _offCacheDbo(code: 'off-cached', name: 'Branded Chicken Pie'),
        );
        // FDC remote returns its own match for the same query.
        productsRepository.fdcResults['chicken'] = [
          _meal(
              code: 'fdc-1',
              name: 'Chicken, raw',
              source: MealSourceEntity.fdc),
        ];

        final result = await useCase.searchFDCFoodByString('chicken');

        expect(result.meals.map((m) => m.code), ['fdc-1']);
        expect(
          result.meals.every((m) => m.source != MealSourceEntity.off),
          isTrue,
        );
      },
    );

    test(
      'cached FDC food does not leak into the OFF products search',
      () async {
        cachedOffMealDataSource.meals.add(
          _fdcCacheDbo(code: 'fdc-cached', name: 'Chicken, raw'),
        );
        productsRepository.offResults['chicken'] = [
          _meal(
              code: 'off-1',
              name: 'Chicken Pie',
              source: MealSourceEntity.off),
        ];

        final result = await useCase.searchOFFProductsByString('chicken');

        expect(result.meals.map((m) => m.code), ['off-1']);
        expect(
          result.meals.every((m) => m.source != MealSourceEntity.fdc),
          isTrue,
        );
      },
    );
  });

  // #576: the All list ranks what the user has logged above the rest of
  // the merged page, so each search reports which of its results those are.
  group('SearchProductsUseCase recentlyLoggedKeys', () {
    late _FakeProductsRepository productsRepository;
    late _FakeGetIntakeUsecase getIntakeUsecase;
    late _FakeCustomMealDataSource customMealDataSource;
    late _FakeRemoteSearchCacheDataSource cache;
    late _FakeGetConfigUsecase getConfigUsecase;
    late SearchProductsUseCase useCase;

    setUp(() {
      productsRepository = _FakeProductsRepository();
      getIntakeUsecase = _FakeGetIntakeUsecase();
      customMealDataSource = _FakeCustomMealDataSource();
      cache = _FakeRemoteSearchCacheDataSource();
      getConfigUsecase = _FakeGetConfigUsecase();
      useCase = SearchProductsUseCase(
        productsRepository,
        getIntakeUsecase,
        customMealDataSource,
        cache,
        _FakeRecipeDataSource(),
        getConfigUsecase,
      );
    });

    MealEntity off(String code, String name) =>
        _meal(code: code, name: name, source: MealSourceEntity.off);
    MealEntity fdc(String code, String name, {String? backendSource}) => _meal(
      code: code,
      name: name,
      source: MealSourceEntity.fdc,
      backendSource: backendSource,
    );

    test('names logged results on the page, most recent first', () async {
      productsRepository.offResults['banana'] = [
        off('b-1', 'Banana'),
        off('b-2', 'Banana chips'),
        off('b-3', 'Banana bread'),
      ];
      getIntakeUsecase.recentIntake = [
        _intake('i-1', off('b-3', 'Banana bread')),
        _intake('i-2', off('b-2', 'Banana chips')),
      ];

      final result = await useCase.searchOFFProductsByString('banana');

      expect(result.recentlyLoggedKeys.toList(), ['off:b-3', 'off:b-2']);
    });

    test('a blank search names nothing logged', () async {
      getIntakeUsecase.recentIntake = [_intake('i-1', off('b-1', 'Banana'))];

      final result = await useCase.searchOFFProductsByString('  ');

      expect(result.recentlyLoggedKeys, isEmpty);
    });

    test('leaves out logged records the search did not return', () async {
      productsRepository.offResults['banana'] = [off('b-1', 'Banana')];
      getIntakeUsecase.recentIntake = [
        _intake('i-1', off('a-1', 'Apple')),
        _intake('i-2', off('b-gone', 'Banana split')),
      ];

      final result = await useCase.searchOFFProductsByString('banana');

      expect(result.recentlyLoggedKeys, isEmpty);
    });

    test('only names records of the source searched', () async {
      productsRepository.fdcResults['banana'] = [fdc('b-1', 'Banana, raw')];
      getIntakeUsecase.recentIntake = [
        _intake('i-1', off('b-1', 'Banana')),
        _intake('i-2', fdc('b-1', 'Banana, raw')),
      ];

      final result = await useCase.searchFDCFoodByString('banana');

      expect(result.recentlyLoggedKeys.toList(), ['fdc:b-1']);
    });

    test(
      'custom meals are not named: they already rank as the user\'s own',
      () async {
        final custom = _meal(
          code: 'c-1',
          name: 'Banana porridge',
          source: MealSourceEntity.custom,
        );
        getIntakeUsecase.recentIntake = [_intake('i-1', custom)];

        final result = await useCase.searchOFFProductsByString('banana');

        expect(result.meals, [custom]);
        expect(result.recentlyLoggedKeys, isEmpty);
      },
    );

    test(
      'a failed source still names the logged copy the cache answered',
      () async {
        await cache.cache(MealDBO.fromMealEntity(off('b-1', 'Banana')));
        productsRepository.offThrowOn.add('banana');
        getIntakeUsecase.recentIntake = [_intake('i-1', off('b-1', 'Banana'))];

        final result = await useCase.searchOFFProductsByString('banana');

        expect(result.remoteSourceFailed, isTrue);
        expect(result.meals.map((m) => m.code), ['b-1']);
        expect(result.recentlyLoggedKeys.toList(), ['off:b-1']);
      },
    );

    test('a logged record from a disabled food source stays hidden', () async {
      await cache.cache(
        MealDBO.fromMealEntity(fdc('bls-1', 'Apfel roh', backendSource: 'bls')),
      );
      getConfigUsecase.foodSourceToggles = {'bls': false};
      getIntakeUsecase.recentIntake = [
        _intake('i-1', fdc('bls-1', 'Apfel roh', backendSource: 'bls')),
      ];

      final result = await useCase.searchFDCFoodByString('apfel');

      expect(result.meals, isEmpty);
      expect(result.recentlyLoggedKeys, isEmpty);
    });
  });

  group('SearchProductsUseCase recipes integration', () {
    late _FakeProductsRepository productsRepository;
    late _FakeGetIntakeUsecase getIntakeUsecase;
    late _FakeCustomMealDataSource customMealDataSource;
    late _FakeRemoteSearchCacheDataSource cachedOffMealDataSource;
    late _FakeRecipeDataSource recipeDataSource;
    late _FakeGetConfigUsecase getConfigUsecase;
    late SearchProductsUseCase useCase;

    setUp(() {
      productsRepository = _FakeProductsRepository();
      getIntakeUsecase = _FakeGetIntakeUsecase();
      customMealDataSource = _FakeCustomMealDataSource();
      cachedOffMealDataSource = _FakeRemoteSearchCacheDataSource();
      recipeDataSource = _FakeRecipeDataSource();
      getConfigUsecase = _FakeGetConfigUsecase();
      useCase = SearchProductsUseCase(
        productsRepository,
        getIntakeUsecase,
        customMealDataSource,
        cachedOffMealDataSource,
        recipeDataSource,
        getConfigUsecase,
      );
    });

    test('saved recipe matching the search appears with recipe source',
        () async {
      recipeDataSource.recipes
          .add(_recipeDbo(id: 'r-1', name: 'Vanilla Cake'));
      productsRepository.offResults['cake'] = const [];

      final result = await useCase.searchOFFProductsByString('cake');

      expect(result.meals, hasLength(1));
      expect(result.meals.first.name, 'Vanilla Cake');
      expect(result.meals.first.source, MealSourceEntity.recipe);
      expect(result.meals.first.code, 'r-1');
    });

    test('recipe and custom meal with the same name do not dedup-collide',
        () async {
      recipeDataSource.recipes
          .add(_recipeDbo(id: 'r-1', name: 'Banana Bread'));
      customMealDataSource.meals
          .add(_customMealDbo(code: 'cm-1', name: 'Banana Bread'));
      productsRepository.offResults['banana'] = const [];

      final result = await useCase.searchOFFProductsByString('banana');

      // Both appear because dedup is namespaced by source.
      expect(result.meals, hasLength(2));
      final sources = result.meals.map((m) => m.source).toSet();
      expect(sources,
          containsAll([MealSourceEntity.custom, MealSourceEntity.recipe]));
    });

    test('a recipe matches every search word, in any order and ending',
        () async {
      recipeDataSource.recipes.add(_recipeDbo(id: 'r-1', name: 'Tomato Soup'));
      recipeDataSource.recipes.add(_recipeDbo(id: 'r-2', name: 'Pancake'));

      Future<List<String?>> names(String query) async =>
          (await useCase.searchOFFProductsByString(query))
              .meals
              .map((m) => m.name)
              .toList();

      expect(await names('soup tomato'), ['Tomato Soup']);
      expect(await names('pancakes'), ['Pancake']);
      // The substring match still finds a half-typed word.
      expect(await names('toma'), ['Tomato Soup']);
      expect(await names('soup lentil'), isEmpty);
    });

    test('a custom meal matches every search word, in any order and ending',
        () async {
      customMealDataSource.meals
          .add(_customMealDbo(code: 'cm-1', name: 'Overnight oats'));

      final result = await useCase.searchFDCFoodByString('oat overnight');

      expect(result.meals.map((m) => m.code), ['cm-1']);
    });

    test('cached remote results keep the substring match only', () async {
      cachedOffMealDataSource.meals
          .add(_offCacheDbo(code: 'off-1', name: 'Tomato Soup'));

      final result = await useCase.searchOFFProductsByString('soup tomato');

      expect(result.meals, isEmpty);
    });

    test('recipe outranks OFF cache hit for the same search string', () async {
      recipeDataSource.recipes
          .add(_recipeDbo(id: 'r-1', name: 'Tomato Soup'));
      cachedOffMealDataSource.meals.add(
        _offCacheDbo(code: 'off-1', name: 'Tomato Soup canned'),
      );
      productsRepository.offResults['tomato'] = const [];

      final result = await useCase.searchOFFProductsByString('tomato');

      // Recipe (priority 2) appears before OFF cache (priority 4).
      expect(result.meals.first.source, MealSourceEntity.recipe);
    });
  });
}

RecipeDBO _recipeDbo({
  required String id,
  required String name,
}) {
  return RecipeDBO(
    id: id,
    name: name,
    description: null,
    ingredients: [],
    totalWeightG: 100,
    aggregatedNutrimentsPer100: MealNutrimentsDBO(
      energyKcal100: 0,
      carbohydrates100: null,
      fat100: null,
      proteins100: null,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    createdAt: DateTime.utc(2024, 1, 1),
    updatedAt: DateTime.utc(2024, 1, 1),
    servingsCount: null,
    tags: null,
    imagePath: null,
  );
}

MealDBO _customMealDbo({required String code, required String name}) =>
    _meaDboWithSource(code: code, name: name, source: MealSourceDBO.custom);

MealDBO _offCacheDbo({
  required String code,
  required String name,
  bool? detailed,
}) =>
    _meaDboWithSource(
      code: code,
      name: name,
      source: MealSourceDBO.off,
      detailed: detailed,
    );

MealDBO _fdcCacheDbo({required String code, required String name}) =>
    _meaDboWithSource(code: code, name: name, source: MealSourceDBO.fdc);

MealDBO _meaDboWithSource({
  required String code,
  required String name,
  required MealSourceDBO source,
  bool? detailed,
}) {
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
    source: source,
    nutriments: MealNutrimentsDBO(
      energyKcal100: 0,
      carbohydrates100: null,
      fat100: null,
      proteins100: null,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    detailed: detailed,
  );
}

MealEntity _meal({
  required String code,
  required String name,
  required MealSourceEntity source,
  String? backendSource,
  List<MealPortionEntity> portions = const [],
}) {
  return MealEntity(
    code: code,
    name: name,
    brands: null,
    thumbnailImageUrl: null,
    mainImageUrl: null,
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: 'g',
    servingSize: null,
    nutriments: MealNutrimentsEntity.empty(),
    source: source,
    backendSource: backendSource,
    portions: portions,
  );
}

IntakeEntity _intake(String id, MealEntity meal) {
  return IntakeEntity(
    id: id,
    unit: 'g',
    amount: 100,
    type: IntakeTypeEntity.breakfast,
    meal: meal,
    dateTime: DateTime.utc(2024, 1, 1),
  );
}
