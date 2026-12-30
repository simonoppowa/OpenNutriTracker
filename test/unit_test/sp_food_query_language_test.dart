import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:http/http.dart' as http;
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/utils/app_locale.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/data/data_sources/off_data_source.dart';
import 'package:opennutritracker/features/add_meal/data/data_sources/sp_food_data_source.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_food_dto.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/meal_relevance_ranker.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/hive_test_setup.dart';

class _Food {
  const _Food(this.id, this.en, [this.names = const {}, this.source = 'bls']);
  final int id;
  final String en;
  final Map<String, String> names;
  final String source;
}

final _cjk = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]',
  unicode: true,
);
final _separators = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// The backend's search functions over [foods]. [migrated] is whether the
/// `2026-12-24_search_translation_substring_multi` migration has run: with
/// it Chinese matches by substring and the multi function exists; without
/// it a Chinese name is one token and the multi call answers as PostgREST
/// does for a function it does not know.
class _Backend extends http.BaseClient {
  _Backend(this.foods, {this.migrated = true});

  final List<_Food> foods;
  final bool migrated;

  /// Function name to the HTTP status it fails with.
  final failing = <String, int>{};
  final calls = <(String, Map<String, dynamic>)>[];

  List<String> get functions => [for (final (fn, _) in calls) fn];

  bool _matches(String name, String term) {
    final words = term.toLowerCase().split(_separators)..remove('');
    if (words.isEmpty) return false;
    if (migrated && _cjk.hasMatch(term)) {
      return words.every(name.toLowerCase().contains);
    }
    final tokens = name.toLowerCase().split(_separators);
    return words.every(tokens.contains);
  }

  List<Map<String, dynamic>> _translations(String term, List<String> locales) =>
      [
        for (final food in foods)
          for (final locale
              in locales
                  .where((loc) => _matches(food.names[loc] ?? '', term))
                  .take(1))
            {
              'food_id': food.id,
              'description': food.names[locale],
              'source': 'machine',
              'has_portion': true,
            },
      ];

  Map<String, dynamic> _summary(_Food food) => {
    'food_id': food.id,
    'source': food.source,
    'source_code': '${food.id}',
    'name': food.en,
    'has_portion': true,
  };

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final fn = request.url.pathSegments.last;
    final body =
        jsonDecode((request as http.Request).body) as Map<String, dynamic>;
    calls.add((fn, body));
    http.StreamedResponse answer(int status, Object json) =>
        http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode(json))),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: request,
        );

    if (failing[fn] case final status?) {
      return answer(status, {'code': '57014', 'message': 'timeout'});
    }
    final sources = body['sources'] as List?;
    bool enabled(_Food food) =>
        sources == null || sources.contains(food.source);
    switch (fn) {
      case SPConst.searchFoodSummaryFn:
        return answer(200, [
          for (final food in foods)
            if (enabled(food) && _matches(food.en, body['term'] as String))
              _summary(food),
        ]);
      case SPConst.searchFoodTranslationFn:
        return answer(
          200,
          _translations(body['term'] as String, [
            body['loc'] as String,
          ]).take(body['max_rows'] as int).toList(),
        );
      case SPConst.searchFoodTranslationMultiFn when migrated:
        return answer(
          200,
          _translations(
            body['term'] as String,
            (body['locs'] as List).cast<String>(),
          ).take(body['max_rows'] as int).toList(),
        );
      case SPConst.foodSummaryByIdsFn:
        return answer(200, [
          for (final food in foods)
            if (enabled(food) && (body['ids'] as List).contains(food.id))
              _summary(food),
        ]);
    }
    return answer(404, {
      'code': 'PGRST202',
      'message': 'Could not find the function public.$fn in the schema cache',
    });
  }
}

class _Config extends Fake implements ConfigDataSource {
  _Config(this.toggles);
  final Map<String, bool>? toggles;

  @override
  Future<Map<String, bool>?> getFoodSourceToggles() async => toggles;
}

class _Off extends Fake implements OFFDataSource {}

class _NoIntake extends Fake implements GetIntakeUsecase {
  @override
  Future<List<IntakeEntity>> getRecentIntake() async => const [];

  @override
  Future<List<IntakeEntity>> getRecentIntakeIncludingHidden() async => const [];
}

class _NoCustomMeals extends Fake implements CustomMealDataSource {
  @override
  List<MealDBO> getAllCustomMeals() => const [];
}

class _NoRecipes extends Fake implements RecipeDataSource {
  @override
  List<RecipeDBO> getAllRecipes() => const [];
}

class _AppConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      ConfigEntity(true, true, false, AppThemeEntity.system);
}

/// "Pasta" is Turkish for cake: fifteen cakes by their Turkish name, and
/// forty foods that match by their English one.
final _pasta = [
  for (var i = 10; i < 25; i++)
    _Food(i, 'Cake $i', {'tr': 'Pasta, kremalı $i'}),
  for (var i = 50; i < 90; i++) _Food(i, 'Pasta, cooked $i'),
];

const _foods = [
  _Food(1, 'Egg, whole', {'zh': '鸡蛋', 'de': 'Ei, ganz', 'uk': 'Яйце, ціле'}),
  _Food(2, 'Egg, free range', {'zh': '土鸡蛋', 'de': 'Ei, Freiland'}),
  _Food(3, 'Buckwheat', {'uk': 'Гречка', 'ru': 'Гречка', 'de': 'Buchweizen'}),
  _Food(4, 'Potato, boiled', {'de': 'Kartoffel, gekocht', 'it': 'Patata'}),
  _Food(5, 'Milk, whole', {'it': 'Latte, intero', 'de': 'Milch, voll'}),
  _Food(6, 'Coffee, latte', {'de': 'Milchkaffee', 'it': 'Caffellatte'}),
  _Food(7, 'Chips, corn', {'de': 'Chips, Mais'}),
  _Food(8, 'Chips, potato', {'de': 'Kartoffelscheiben'}),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void serve(_Backend backend, {Map<String, bool>? toggles}) {
    locator.registerSingleton<SupabaseClient>(
      SupabaseClient('http://backend.invalid', 'test-key', httpClient: backend),
    );
    locator.registerSingleton<ConfigDataSource>(_Config(toggles));
  }

  tearDown(() async {
    AppLocale.reset();
    await locator.unregister<SupabaseClient>();
    await locator.unregister<ConfigDataSource>();
  });

  Future<List<SpFoodDTO>> search(
    String app,
    String query, {
    bool forResolution = false,
  }) {
    AppLocale.select(app);
    return SpFoodDataSource().fetchSearchWordResults(
      query,
      forResolution: forResolution,
    );
  }

  List<String?> names(List<SpFoodDTO> foods) => [
    for (final food in foods) food.displayName,
  ];

  group('Han', () {
    for (final app in ['en', 'de', 'uk', 'zh']) {
      test('in a $app app finds the names that contain the word', () async {
        final backend = _Backend(_foods);
        serve(backend);

        final foods = await search(app, '鸡蛋');

        expect(names(foods), ['鸡蛋', '土鸡蛋']);
        expect(foods.first.displayNameIsMachineTranslated, isTrue);
        // The old function answers this, and no name in another script is
        // asked for.
        expect(backend.functions, [
          SPConst.searchFoodTranslationFn,
          SPConst.foodSummaryByIdsFn,
        ]);
        expect(backend.calls.first.$2['loc'], 'zh');
      });
    }

    test('against the old backend still finds the whole name', () async {
      serve(_Backend(_foods, migrated: false));

      expect(names(await search('en', '鸡蛋')), ['鸡蛋']);
    });
  });

  group('Cyrillic', () {
    test('in an English app searches Ukrainian and Russian', () async {
      final backend = _Backend(_foods);
      serve(backend);

      expect(names(await search('en', 'гречка')), ['Гречка']);
      expect(backend.calls.first.$1, SPConst.searchFoodTranslationMultiFn);
      expect(backend.calls.first.$2['locs'], ['uk', 'ru']);
    });

    test('in a Ukrainian app stays in Ukrainian when that matches', () async {
      final backend = _Backend(_foods);
      serve(backend);

      expect(names(await search('uk', 'яйце')), ['Яйце, ціле']);
      expect(backend.functions, [
        SPConst.searchFoodTranslationFn,
        SPConst.foodSummaryByIdsFn,
      ]);
    });

    test('in a Ukrainian app tries Russian when it does not', () async {
      final backend = _Backend(const [
        _Food(1, 'Onion', {'uk': 'Цибуля', 'ru': 'Лук'}),
      ]);
      serve(backend);

      expect(names(await search('uk', 'лук')), ['Лук']);
      expect(backend.calls[1].$2['loc'], 'ru');
    });

    test('against the old backend finds nothing, and does not fail', () async {
      final backend = _Backend(_foods, migrated: false);
      serve(backend);

      expect(await search('en', 'гречка'), isEmpty);
      expect(backend.functions, [SPConst.searchFoodTranslationMultiFn]);
    });
  });

  group('Latin', () {
    test('an English match in an English app is one request', () async {
      final backend = _Backend(_foods);
      serve(backend);

      expect(names(await search('en', 'egg')), [
        'Egg, whole',
        'Egg, free range',
      ]);
      expect(backend.functions, [SPConst.searchFoodSummaryFn]);
    });

    test('a German word in an English app finds the German name', () async {
      final backend = _Backend(_foods);
      serve(backend);

      expect(names(await search('en', 'Kartoffel')), ['Kartoffel, gekocht']);
      expect(backend.functions, [
        SPConst.searchFoodSummaryFn,
        SPConst.searchFoodTranslationMultiFn,
        SPConst.foodSummaryByIdsFn,
      ]);
      expect(backend.calls[1].$2['locs'], SPConst.translationLocalesOf(.latin));
    });

    test('an English word does not bring its Italian namesake', () async {
      serve(_Backend(_foods));

      expect(names(await search('en', 'latte')), ['Coffee, latte']);
    });

    test('an Italian word in a German app leaves out German', () async {
      final backend = _Backend(_foods);
      serve(backend);

      expect(names(await search('de', 'patata')), ['Patata']);
      expect(backend.calls[2].$2['locs'], isNot(contains('de')));
    });

    test('an English word in a Chinese app finds the English name', () async {
      serve(_Backend(_foods));

      expect(names(await search('zh', 'buckwheat')), ['Buckwheat']);
    });

    test('a few translated matches no longer hide the English ones', () async {
      serve(_Backend(_foods));

      // 7 matches in both languages and keeps its German name; 8 matches in
      // English only.
      expect(names(await search('de', 'chips')), [
        'Chips, Mais',
        'Chips, potato',
      ]);
    });

    test('a better English match stays behind a translated one', () async {
      serve(
        _Backend(const [
          _Food(1, 'Bread with toast', {'de': 'Brot Toast Mischung'}),
          _Food(2, 'Toast', {'de': 'Röstbrot'}),
        ]),
      );

      expect(names(await search('de', 'toast')), [
        'Brot Toast Mischung',
        'Toast',
      ]);
    });

    test('English fills a page and pushes no translated name off it', () async {
      serve(_Backend(_pasta));

      final found = names(await search('tr', 'pasta'));

      expect(found, hasLength(SPConst.maxNumberOfItems));
      expect(found.take(15), everyElement(startsWith('Pasta, kremalı')));
      expect(found.skip(15), everyElement(startsWith('Pasta, cooked')));
    });

    test('the resolver gets no English beside a translated name', () async {
      final backend = _Backend(_pasta);
      serve(backend);

      final found = names(await search('tr', 'pasta', forResolution: true));

      expect(found, hasLength(15));
      expect(found, everyElement(startsWith('Pasta, kremalı')));
      expect(backend.functions, isNot(contains(SPConst.searchFoodSummaryFn)));
    });

    test(
      'the resolver still gets English when nothing is translated',
      () async {
        serve(_Backend(_foods));

        expect(
          names(await search('de', 'potato', forResolution: true)),
          unorderedEquals(['Potato, boiled', 'Chips, potato']),
        );
      },
    );

    group('when a switched-off source holds most translated matches', () {
      // The BLS rows are switched off. The source filter runs before the cut
      // to a page (#1272), so they take no place from the FDC ones.
      List<_Food> tofu({bool translated = true}) => [
        for (var i = 10; i < 40; i++) _Food(i, 'Tofu $i', {'de': 'Tofu, $i'}),
        for (var i = 50; i < 60; i++)
          _Food(
            i,
            'Tofu $i',
            translated ? {'de': 'Tofu, sorte $i'} : const {},
            'fdc_survey',
          ),
      ];

      test('no food with a German name is shown under its English', () async {
        serve(_Backend(tofu()), toggles: {'bls': false});

        expect(
          names(await search('de', 'tofu')),
          unorderedEquals([for (var i = 50; i < 60; i++) 'Tofu, sorte $i']),
        );
      });

      test('nor when the backend held back more German names', () async {
        // The wider search stops at a thousand rows, before the last food.
        serve(
          _Backend([
            for (var i = 0; i < 5; i++)
              _Food(i, 'Tofu $i', {'de': 'Tofu, sorte $i'}, 'fdc_survey'),
            for (var i = 10; i < 1010; i++)
              _Food(i, 'Tofu $i', {'de': 'Tofu, $i'}),
            const _Food(2000, 'Tofu 2000', {'de': 'Tofu, fest'}, 'fdc_survey'),
          ]),
          toggles: {'bls': false},
        );

        expect(
          names(await search('de', 'tofu')),
          unorderedEquals([for (var i = 0; i < 5; i++) 'Tofu, sorte $i']),
        );
      });

      test('English still answers when no translated row is left', () async {
        serve(_Backend(tofu(translated: false)), toggles: {'bls': false});

        expect(
          names(await search('de', 'tofu')),
          unorderedEquals([for (var i = 50; i < 60; i++) 'Tofu $i']),
        );
      });
    });

    test('a full translated page asks for nothing else', () async {
      final backend = _Backend([
        for (var i = 0; i < 25; i++) _Food(i, 'Tofu $i', {'de': 'Tofu, $i'}),
      ]);
      serve(backend);

      expect(await search('de', 'tofu'), hasLength(SPConst.maxNumberOfItems));
      expect(backend.functions, isNot(contains(SPConst.searchFoodSummaryFn)));
    });

    test('merged results stop at a page, one row per food', () async {
      serve(
        _Backend([
          for (var i = 0; i < 40; i++)
            _Food(i, 'Tofu $i', i < 15 ? {'de': 'Tofu, $i'} : const {}),
        ]),
      );

      final foods = await search('de', 'tofu');

      expect(foods, hasLength(SPConst.maxNumberOfItems));
      expect({for (final food in foods) food.foodId}, hasLength(20));
      expect(names(foods).take(15), everyElement(startsWith('Tofu, ')));
    });

    test('against the old backend a miss is empty, as before', () async {
      serve(_Backend(_foods, migrated: false));

      expect(await search('en', 'Kartoffel'), isEmpty);
      expect(names(await search('de', 'Kartoffel')), ['Kartoffel, gekocht']);
    });
  });

  group('nothing found', () {
    for (final (app, query) in [
      ('en', '龘'),
      ('de', 'фыва'),
      ('zh', 'qqqq'),
      ('de', '🍎'),
      ('en', '100'),
    ]) {
      test('"$query" in a $app app is an empty list', () async {
        serve(_Backend(_foods));

        expect(await search(app, query), isEmpty);
      });
    }
  });

  test('a source switched off stays off in every language', () async {
    serve(
      _Backend(const [
        _Food(1, 'Potato', {'de': 'Kartoffel, BLS', 'zh': '土豆'}),
        _Food(2, 'Potato, NFS', {'de': 'Kartoffel', 'zh': '炒土豆'}, 'fdc_survey'),
      ]),
      toggles: {'bls': false},
    );

    expect(names(await search('en', '土豆')), ['炒土豆']);
    expect(names(await search('en', 'Kartoffel')), ['Kartoffel']);
    expect(names(await search('de', 'potato')), ['Potato, NFS']);
  });

  group('through the search use case', () {
    late Box<MealDBO> cacheBox;
    late Box<int> timestampsBox;
    late SearchProductsUseCase useCase;

    setUpAll(() {
      Hive.init('.');
      registerHiveAdaptersOnce();
    });

    setUp(() async {
      final stamp = DateTime.now().microsecondsSinceEpoch;
      cacheBox = await Hive.openBox<MealDBO>('query_language_$stamp');
      timestampsBox = await Hive.openBox<int>('query_language_ts_$stamp');
      useCase = SearchProductsUseCase(
        ProductsRepository(_Off(), SpFoodDataSource()),
        _NoIntake(),
        _NoCustomMeals(),
        RemoteSearchCacheDataSource(cacheBox, timestampsBox),
        _NoRecipes(),
        _AppConfig(),
      );
    });

    tearDown(() async {
      await cacheBox.deleteFromDisk();
      await timestampsBox.deleteFromDisk();
    });

    Future<List<MealEntity>> searchMeals(String query) async =>
        (await useCase.searchFDCFoodByString(query)).meals;

    List<String?> mealNames(Iterable<MealEntity> meals) => [
      for (final meal in meals) meal.name,
    ];

    List<String?> cachedNames() => [
      for (final meal in cacheBox.values) meal.name,
    ];

    test('the resolver picks the food in the app language', () async {
      serve(_Backend(_pasta));
      AppLocale.select('tr');

      final resolved = await ResolveParsedMealsUseCase(
        useCase,
      ).resolve([ParsedMealItem(query: 'pasta')]);

      expect(resolved.single.selected!.name, startsWith('Pasta, kremalı'));
    });

    test('the All tab lists the app language first and drops none', () async {
      serve(_Backend(_pasta));
      AppLocale.select('tr');

      final merged = mealNames(
        mergeAndRankMeals(const [], await searchMeals('pasta'), 'pasta'),
      );

      expect(merged, hasLength(SPConst.maxNumberOfItems));
      expect(merged.take(15), everyElement(startsWith('Pasta, kremalı')));
    });

    test('a Chinese search does not rename a cached food', () async {
      serve(
        _Backend(const [
          _Food(1, 'Rice, white, glutinous', {'zh': '糯米饭'}),
          _Food(2, 'Rice, fried', {'zh': '炒米饭'}),
        ]),
      );
      AppLocale.select('en');
      await searchMeals('glutinous');
      expect(cachedNames(), ['Rice, white, glutinous']);

      // The page shows the names that match; the cache keeps the one it
      // had, and takes a food it did not know.
      expect(mealNames(await searchMeals('米饭')), ['糯米饭', '炒米饭']);
      expect(cachedNames(), ['Rice, white, glutinous', '炒米饭']);

      // An English search puts the English name back over a Chinese one.
      await searchMeals('fried');
      expect(cachedNames(), ['Rice, white, glutinous', 'Rice, fried']);
    });

    test('a cached food answers offline after a Chinese search', () async {
      final backend = _Backend(const [
        _Food(1, 'Rice, white, glutinous', {'zh': '糯米饭'}),
      ]);
      serve(backend);
      AppLocale.select('en');
      await searchMeals('rice');
      await searchMeals('米饭');

      backend.failing[SPConst.searchFoodSummaryFn] = 400;

      expect(mealNames(await searchMeals('rice')), ['Rice, white, glutinous']);
    });

    test('an English match does not rename a translated food', () async {
      serve(_Backend(_foods));
      AppLocale.select('de');
      await searchMeals('Kartoffelscheiben');
      expect(cachedNames(), ['Kartoffelscheiben']);

      expect(mealNames(await searchMeals('chips')), [
        'Chips, Mais',
        'Chips, potato',
      ]);
      expect(cachedNames(), ['Kartoffelscheiben', 'Chips, Mais']);
    });
  });

  group('a failed call', () {
    test('for English names keeps the translated ones', () async {
      final backend = _Backend(_foods)
        ..failing[SPConst.searchFoodSummaryFn] = 500;
      serve(backend);

      expect(names(await search('de', 'chips')), ['Chips, Mais']);
    });

    test('for English names with nothing translated is an error', () async {
      final backend = _Backend(_foods)
        ..failing[SPConst.searchFoodSummaryFn] = 500;
      serve(backend);

      await expectLater(
        search('en', 'egg'),
        throwsA(isA<PostgrestException>()),
      );
    });

    // The app's language or English has answered "nothing" by then, and
    // that answer stands.
    for (final (app, query) in [('en', 'Kartoffel'), ('de', 'patata')]) {
      test('for the other languages leaves "$query" empty in $app', () async {
        final backend = _Backend(_foods)
          ..failing[SPConst.searchFoodTranslationMultiFn] = 500;
        serve(backend);

        expect(await search(app, query), isEmpty);
        expect(
          backend.functions.where(
            (fn) => fn == SPConst.searchFoodTranslationMultiFn,
          ),
          hasLength(1),
        );
      });
    }

    test('of the new function is an error, not "no results"', () async {
      final backend = _Backend(_foods)
        ..failing[SPConst.searchFoodTranslationMultiFn] = 500;
      serve(backend);

      await expectLater(
        search('en', 'гречка'),
        throwsA(isA<PostgrestException>()),
      );
    });
  });
}
