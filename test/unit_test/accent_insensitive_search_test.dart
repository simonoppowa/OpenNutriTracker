import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/util/meal_relevance_ranker.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

import '../helpers/fake_favourites.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Every place that compares typed text with a food's name finds it with or
/// without accents, and puts a match with the accents as typed first (#576).
/// Which letters fold, and to what, is pinned in `search_text_test`. The
/// recipes page and the activity list have widget tests of their own.
void main() {
  late Box<MealDBO> customMealBox;
  late Box<IntakeDBO> intakeBox;
  late Box<MealDBO> cacheBox;
  late Box<RecipeDBO> recipeBox;
  late Box<DateTime> hiddenRecentBox;
  late CustomMealDataSource library;
  late _Remote remote;

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    final tag = DateTime.now().microsecondsSinceEpoch;
    customMealBox = await Hive.openBox<MealDBO>('accents_custom_$tag');
    intakeBox = await Hive.openBox<IntakeDBO>('accents_intake_$tag');
    cacheBox = await Hive.openBox<MealDBO>('accents_cache_$tag');
    recipeBox = await Hive.openBox<RecipeDBO>('accents_recipes_$tag');
    hiddenRecentBox = await Hive.openBox<DateTime>('accents_hidden_$tag');
    library = CustomMealDataSource(
      FakeHiveDBProvider(customMealBox: customMealBox),
    );
    remote = _Remote();
  });

  tearDown(() async {
    for (final box in [
      customMealBox,
      intakeBox,
      cacheBox,
      recipeBox,
      hiddenRecentBox,
    ]) {
      await box.deleteFromDisk();
    }
  });

  GetIntakeUsecase intakes() {
    final db = FakeHiveDBProvider(
      intakeBox: intakeBox,
      recipeBox: recipeBox,
      hiddenRecentBox: hiddenRecentBox,
    );
    return GetIntakeUsecase(
      IntakeRepository(IntakeDataSource(db)),
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
  }

  SearchProductsUseCase searchUseCase() => SearchProductsUseCase(
    remote,
    intakes(),
    library,
    _Cache(cacheBox),
    RecipeDataSource(FakeHiveDBProvider(recipeBox: recipeBox)),
    _Config(),
  );

  Future<List<String?>> search(String query) async =>
      _names((await searchUseCase().searchOFFProductsByString(query)).meals);

  Future<ResolvedMealItem> resolve(String query) async =>
      (await ResolveParsedMealsUseCase(
        searchUseCase(),
      ).resolve([ParsedMealItem(query: query)])).single;

  Future<List<String?>> recent(RecentMealBloc bloc, String query) async {
    addTearDown(bloc.close);
    bloc.add(LoadRecentMealEvent(searchString: query));
    final state =
        await bloc.stream.firstWhere((s) => s is RecentMealLoadedState)
            as RecentMealLoadedState;
    return _names(state.recentMeals);
  }

  Future<void> log(MealEntity meal, {int day = 3}) => intakeBox.add(
    IntakeDBO(
      id: 'intake-${meal.code}',
      unit: 'g',
      amount: 100,
      type: IntakeTypeDBO.lunch,
      meal: MealDBO.fromMealEntity(meal),
      dateTime: DateTime(2026, 12, day, 12),
    ),
  );

  Future<void> save(MealEntity meal) =>
      library.saveCustomMeal(MealDBO.fromMealEntity(meal));

  Future<void> addRecipe(String id, String name) => recipeBox.add(
    RecipeEntity(
      id: id,
      name: name,
      description: null,
      ingredients: const [],
      totalWeightG: 100,
      aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      servingsCount: null,
    ).toDBO(),
  );

  test('the Recently list finds a name either way round, and a match with '
      'the accents as typed is first', () async {
    await log(_meal('1', 'Pâtes au thon'), day: 5);
    await log(_meal('2', 'Pates maison'), day: 4);
    await log(_meal('3', 'Riz'));
    Future<List<String?>> recently(String query) =>
        recent(RecentMealBloc(intakes(), _Config()), query);

    expect(await recently('pates'), ['Pates maison', 'Pâtes au thon']);
    expect(await recently('Pâtes'), ['Pâtes au thon', 'Pates maison']);
    // Words out of order, one accent missing.
    expect(await recently('thon pates'), ['Pâtes au thon']);
  });

  test('the ingredient picker does the same over its own list', () async {
    final bloc = RecentMealBloc.fromSource(
      () async => [_meal('1', 'Crème fraîche'), _meal('2', 'Sel')],
      _Config(),
    );

    expect(await recent(bloc, 'creme fraiche'), ['Crème fraîche']);
  });

  test('Favourites do the same, on the brand too', () async {
    final favourites = FakeFavourites()
      ..add(_meal('1', 'Eau minérale', brands: 'Nestlé'))
      ..add(_meal('2', 'Nestle Kakao'))
      ..add(_meal('3', 'Brot'));
    final bloc = FavouriteMealBloc(favourites.get, _Config());
    addTearDown(() async {
      await bloc.close();
      await favourites.dispose();
    });
    Future<List<String?>> starred(String query) async {
      bloc.add(LoadFavouriteMealEvent(searchString: query));
      final state =
          await bloc.stream.firstWhere((s) => s is FavouriteMealLoadedState)
              as FavouriteMealLoadedState;
      return _names(state.favourites);
    }

    expect(await starred('nestle'), ['Nestle Kakao', 'Eau minérale']);
    expect(await starred('nestlé'), ['Eau minérale', 'Nestle Kakao']);
  });

  test('saved meals, recipes, logged one-offs and cached products are found '
      'by the search', () async {
    await save(_meal('1', 'Crème brûlée'));
    await addRecipe('2', 'Crème anglaise');
    await log(_meal('3', 'Crème de marrons'));
    await cacheBox.add(
      MealDBO.fromMealEntity(
        _meal('4', 'Crème dessert', source: MealSourceEntity.off),
      ),
    );

    expect(await search('creme'), [
      'Crème brûlée',
      'Crème anglaise',
      'Crème de marrons',
      'Crème dessert',
    ]);
  });

  test('in the search a name with the accents as typed is first', () async {
    await save(_meal('1', 'Crème brûlée'));
    await save(_meal('2', 'Creme caramel'));

    expect(await search('creme'), ['Creme caramel', 'Crème brûlée']);
    expect(await search('crème'), ['Crème brûlée', 'Creme caramel']);
  });

  test('the search sends the text as it was typed', () async {
    await search(' Pâtes  Müsli ');
    await search('pates');

    expect(remote.sent, [' Pâtes  Müsli ', 'pates']);
  });

  group('the All list', () {
    MealEntity off(String code, String name, {bool detailed = false}) =>
        _meal(code, name, source: MealSourceEntity.off, detailed: detailed);

    List<String?> all(List<MealEntity> meals, String query) =>
        _names(mergeAndRankMeals(meals, const [], query));

    test('ranks a name that differs only in accents above a longer one, and '
        'the exact name above both', () {
      final meals = [
        off('1', 'Sauce pour pâtes fraîches'),
        off('2', 'Pâtes', detailed: true),
        off('3', 'Pates'),
      ];

      expect(all(meals, 'pates'), [
        'Pates',
        'Pâtes',
        'Sauce pour pâtes fraîches',
      ]);
      expect(all(meals, 'pâtes').first, 'Pâtes');
    });

    test('has the exact name first whatever else the records carry', () {
      final exact = _meal(
        '1',
        'Creme',
        source: MealSourceEntity.fdc,
        machineTranslatedName: true,
      );
      final folded = off('2', 'Crème', detailed: true);

      expect(all([folded, exact], 'creme'), ['Creme', 'Crème']);
      expect(scoreMealRelevance(off('3', 'Käse'), 'kaese'), 0.91);
      expect(scoreMealRelevance(off('3', 'Käse'), 'käse'), 1.0);
      expect(scoreMealRelevance(off('3', 'Käse'), 'brot'), 0.0);
    });

    test('reads a qualifier without its accents', () {
      final meals = [
        _meal('1', 'Lait, entier', source: MealSourceEntity.fdc),
        _meal('2', 'Lait, écrémé', source: MealSourceEntity.fdc),
      ];

      expect(all(meals, 'lait ecreme').first, 'Lait, écrémé');
    });

    test('keeps two products whose names differ only in accents', () {
      expect(
        all([off('1', 'Pâté'), off('2', 'Pate'), off('3', 'Pâte')], 'pate'),
        unorderedEquals(['Pâté', 'Pate', 'Pâte']),
      );
    });

    test('keeps the own foods that only fit without accents above the '
        'database, and below the own foods that fit as typed', () {
      final meals = [
        off('1', 'Creme'),
        _meal('2', 'Crème maison'),
        _meal('3', 'Creme maison'),
      ];

      expect(all(meals, 'creme'), ['Creme maison', 'Crème maison', 'Creme']);
    });
  });

  group('a typed or described meal', () {
    test('is matched to a saved food without its accents, and not as a '
        'guess', () async {
      await save(_meal('1', 'Crème fraîche'));

      final item = await resolve('creme fraiche');

      expect(item.selected?.name, 'Crème fraîche');
      expect(item.isLowConfidence, isFalse);
    });

    test('takes the saved food with the accents as typed first', () async {
      await save(_meal('1', 'Pâte'));
      await save(_meal('2', 'Pate'));

      expect((await resolve('pate')).selected?.name, 'Pate');
      expect((await resolve('pâte')).selected?.name, 'Pâte');
    });

    // It is logged unread, so one loose end is enough: either the accents
    // differ or the text is only part of a word, not both.
    test(
      'is not matched to part of a longer word without its accents',
      () async {
        await save(_meal('1', 'Apfelkuchen'));
        remote.off = [_meal('2', 'Äpfel', source: MealSourceEntity.off)];

        expect((await resolve('Äpfel')).selected?.name, 'Äpfel');
        // As before: with the letters as typed, part of a word is enough.
        expect((await resolve('Apfel')).selected?.name, 'Apfelkuchen');
      },
    );

    test(
      'is not matched to a saved food that only shares some words',
      () async {
        await save(_meal('1', 'Gâteau à la crème'));

        expect((await resolve('creme gateau')).isResolved, isFalse);
        expect((await resolve('  ')).isResolved, isFalse);
      },
    );

    test('takes a logged copy that fits without accents where the saved food '
        'was renamed', () async {
      await save(_meal('1', 'Brulee avec creme'));
      await log(_meal('1', 'Crème brûlée'));

      expect(_names((await resolve('creme brulee')).candidates), [
        'Crème brûlée',
      ]);
    });
  });
}

List<String?> _names(List<MealEntity> meals) => [
  for (final meal in meals) meal.name,
];

MealEntity _meal(
  String code,
  String name, {
  String? brands,
  MealSourceEntity source = MealSourceEntity.custom,
  bool detailed = false,
  bool machineTranslatedName = false,
}) => MealEntity(
  code: code,
  name: name,
  brands: brands,
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: '',
  nutriments: MealNutrimentsEntity.empty(),
  source: source,
  detailed: detailed,
  machineTranslatedName: machineTranslatedName,
);

class _Remote implements ProductsRepository {
  final sent = <String>[];
  List<MealEntity> off = const [];

  @override
  Future<List<MealEntity>> getOFFProductsByString(String searchString) async {
    sent.add(searchString);
    return off;
  }

  @override
  Future<List<MealEntity>> getSupabaseFoodsByString(
    String searchString, {
    bool forResolution = false,
  }) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _Cache implements RemoteSearchCacheDataSource {
  _Cache(this.box);

  final Box<MealDBO> box;

  @override
  List<MealDBO> getAllByMostRecentlyTouched() => box.values.toList();

  @override
  Future<void> cacheFromSearch(Iterable<MealDBO> meals) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _Config implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
