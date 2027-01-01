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
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Where a meal the user made by hand can be found again (#1752), over the
/// real boxes: the saved meals, the search and the Recently list.
void main() {
  late Box<MealDBO> customMealBox;
  late Box<IntakeDBO> intakeBox;
  late Box<IntakeDBO> otherProfileIntakeBox;
  late Box<MealDBO> cacheBox;
  late Box<RecipeDBO> recipeBox;
  late Box<DateTime> hiddenRecentBox;
  late CustomMealDataSource library;

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    final tag = DateTime.now().microsecondsSinceEpoch;
    customMealBox = await Hive.openBox<MealDBO>('findable_custom_$tag');
    intakeBox = await Hive.openBox<IntakeDBO>('findable_intake_$tag');
    otherProfileIntakeBox = await Hive.openBox<IntakeDBO>(
      'findable_other_$tag',
    );
    cacheBox = await Hive.openBox<MealDBO>('findable_cache_$tag');
    recipeBox = await Hive.openBox<RecipeDBO>('findable_recipes_$tag');
    hiddenRecentBox = await Hive.openBox<DateTime>('findable_hidden_$tag');
    library = CustomMealDataSource(
      FakeHiveDBProvider(customMealBox: customMealBox),
    );
  });

  tearDown(() async {
    for (final box in [
      customMealBox,
      intakeBox,
      otherProfileIntakeBox,
      cacheBox,
      recipeBox,
      hiddenRecentBox,
    ]) {
      await box.deleteFromDisk();
    }
  });

  /// [otherProfile] reads as the second profile does: its own diary, the
  /// same shared library.
  GetIntakeUsecase intakes({bool otherProfile = false}) {
    final db = FakeHiveDBProvider(
      intakeBox: otherProfile ? otherProfileIntakeBox : intakeBox,
      recipeBox: recipeBox,
      hiddenRecentBox: hiddenRecentBox,
    );
    return GetIntakeUsecase(
      IntakeRepository(IntakeDataSource(db)),
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
  }

  SearchProductsUseCase searchUseCase({bool otherProfile = false}) =>
      SearchProductsUseCase(
        _NoRemote(),
        intakes(otherProfile: otherProfile),
        library,
        _Cache(cacheBox),
        RecipeDataSource(FakeHiveDBProvider(recipeBox: recipeBox)),
        _Config(),
      );

  Future<List<String?>> search(
    String query, {
    bool otherProfile = false,
  }) async {
    final result = await searchUseCase(
      otherProfile: otherProfile,
    ).searchOFFProductsByString(query);
    return result.meals.map((meal) => meal.name).toList();
  }

  Future<List<String?>> recently(String query) async {
    final bloc = RecentMealBloc(intakes(), _Config());
    addTearDown(bloc.close);
    bloc.add(LoadRecentMealEvent(searchString: query));
    final state =
        await bloc.stream.firstWhere((s) => s is RecentMealLoadedState)
            as RecentMealLoadedState;
    return state.recentMeals.map((meal) => meal.name).toList();
  }

  List<String?> saved() =>
      library.getAllCustomMeals().map((meal) => meal.name).toList();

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

  test('a one-off, a named Quick Add among them, is found by its words in '
      'any order, but is not in the saved meals', () async {
    await log(_meal('uuid-1', 'Nudeln mit Tomate'));

    expect(saved(), isEmpty);
    expect(await search('nudeln mit'), ['Nudeln mit Tomate']);
    expect(await search('Tomate Nudeln'), ['Nudeln mit Tomate']);
    // The entry is in the diary of the profile that logged it, only.
    expect(await search('nudeln', otherProfile: true), isEmpty);
  });

  test('a saved meal is found by its words, from every profile', () async {
    await save(_meal('uuid-1', 'Nudeln mit Tomate'));

    expect(saved(), ['Nudeln mit Tomate']);
    expect(await search('Nudeln Tomate'), ['Nudeln mit Tomate']);
    expect(await search('Nudeln Tomate', otherProfile: true), [
      'Nudeln mit Tomate',
    ]);
    expect(await search('Nudeln Pesto'), isEmpty);
  });

  test('a meal that holds the typed text as one piece is above one that '
      'only holds its words, wherever each comes from', () async {
    await save(_meal('uuid-1', 'Nudeln mit Tomate'));
    await log(_meal('uuid-2', 'Tomate Nudeln Auflauf'));

    expect(await search('tomate nudeln'), [
      'Tomate Nudeln Auflauf',
      'Nudeln mit Tomate',
    ]);
  });

  test('a renamed saved meal is listed as saved, not as an older logged '
      'copy that matches better', () async {
    await save(_meal('uuid-1', 'Nudeln mit Tomate'));
    await log(_meal('uuid-1', 'Tomate Nudeln'));

    expect(await search('tomate nudeln'), ['Nudeln mit Tomate']);

    // The AI logger, which wants the text as one piece, still gets the copy
    // rather than a database food.
    final resolved = await ResolveParsedMealsUseCase(
      searchUseCase(),
    ).resolve([const ParsedMealItem(query: 'tomate nudeln')]);
    expect(resolved.single.candidates.map((meal) => meal.name), [
      'Tomate Nudeln',
    ]);
  });

  test('a saved meal renamed away from the query is not listed as its older '
      'logged copy', () async {
    await save(_meal('uuid-1', 'Stew'));
    await log(_meal('uuid-1', 'Soup'));

    expect(await search('soup'), isEmpty);
    expect(await search('stew'), ['Stew']);

    // The AI logger still gets the copy, as above.
    final resolved = await ResolveParsedMealsUseCase(
      searchUseCase(),
    ).resolve([const ParsedMealItem(query: 'soup')]);
    expect(resolved.single.candidates.map((meal) => meal.name), ['Soup']);

    // Once the meal is no longer saved, the copy is all there is.
    await library.deleteCustomMeal('uuid-1');
    expect(await search('soup'), ['Soup']);
  });

  test('the AI logger finds a saved meal and a logged one-off by the user\'s '
      'words, where the database is searched in English', () async {
    await save(_meal('uuid-1', 'Tortilla de mamá'));
    await log(_meal('uuid-2', 'Gazpacho casero'));

    final resolved = await ResolveParsedMealsUseCase(searchUseCase()).resolve([
      const ParsedMealItem(
        query: 'mom\'s omelette',
        userQuery: 'tortilla de mamá',
      ),
      const ParsedMealItem(query: 'cold tomato soup', userQuery: 'gazpacho'),
      const ParsedMealItem(query: 'bread', userQuery: 'pan'),
    ]);

    expect(resolved.map((row) => row.selected?.name), [
      'Tortilla de mamá',
      'Gazpacho casero',
      null,
    ]);
    expect(resolved.first.isLowConfidence, isFalse);
  });

  test('the Recently list ignores a space after the word and the order of '
      'the words, and stays newest first', () async {
    await log(_meal('uuid-1', 'Nudeln mit Tomate'));

    expect(await recently('Tomate '), ['Nudeln mit Tomate']);
    expect(await recently('tomate nudeln'), ['Nudeln mit Tomate']);
    expect(await recently('tomate reis'), isEmpty);
    // Only spaces is no search.
    expect(await recently('  '), ['Nudeln mit Tomate']);

    // A better match that is older stays below.
    await log(_meal('uuid-2', 'Tomate Nudeln'), day: 1);
    expect(await recently('tomate nudeln'), [
      'Nudeln mit Tomate',
      'Tomate Nudeln',
    ]);
  });
}

MealEntity _meal(String code, String name) => MealEntity(
  code: code,
  name: name,
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: '',
  nutriments: MealNutrimentsEntity.empty(),
  source: MealSourceEntity.custom,
);

class _NoRemote implements ProductsRepository {
  @override
  Future<List<MealEntity>> getOFFProductsByString(String searchString) async =>
      const [];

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
