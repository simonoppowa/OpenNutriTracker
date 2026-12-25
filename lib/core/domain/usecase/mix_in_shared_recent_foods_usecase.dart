import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/shared_recent_foods_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

/// Adds the foods other profiles share to the active profile's recent foods
/// (#1250).
///
/// Sharing goes both ways and needs both sides: the active profile sees
/// shared foods only while it shares its own, and sees only those of
/// profiles that made the same choice for themselves. While it is off, no
/// other profile's box is opened.
class MixInSharedRecentFoodsUsecase {
  /// How many of its latest foods a profile shares. The setting names this
  /// number, so nobody shares years of history without being told.
  static const maxFoodsPerProfile = 50;

  final _log = Logger('MixInSharedRecentFoodsUsecase');
  final ConfigRepository _configRepository;
  final SharedRecentFoodsDataSource _sharedFoods;
  final CustomMealDataSource _customMeals;
  final RecipeRepository _recipes;
  final RemoteSearchCacheDataSource _products;

  MixInSharedRecentFoodsUsecase(
    this._configRepository,
    this._sharedFoods,
    this._customMeals,
    this._recipes,
    this._products,
  );

  /// [ownFoods] in their order, with a shared food after each one until the
  /// shared ones run out. Taking turns puts what was just logged for one
  /// person near the top for the next, and unlike sorting by time it does
  /// not tell when the other person ate it. A food both have is the active
  /// profile's own.
  ///
  /// Returns [ownFoods] when sharing is off or fails.
  Future<List<MealEntity>> call(List<MealEntity> ownFoods) async {
    try {
      final config = await _configRepository.getConfig();
      if (!config.shareRecentFoods) return ownFoods;

      final seen = {for (final food in ownFoods) _keyOf(food)};
      final shared = [
        for (final food in _inTurns(await _offeredFoods()))
          if (seen.add(_keyOf(food))) food,
      ];
      return _inTurns([ownFoods, shared]);
    } catch (error) {
      _log.warning('Could not add shared foods: ${error.runtimeType}');
      return ownFoods;
    }
  }

  Future<List<List<MealEntity>>> _offeredFoods() async {
    final foodsByProfile = await _sharedFoods.getFoodsOfOtherProfiles();
    if (foodsByProfile.isEmpty) return const [];
    final publicFoods = {
      for (final meal in [
        ..._customMeals.getAllCustomMeals(),
        ..._products.getAll(),
      ])
        (meal.source, meal.code ?? meal.name): meal,
    };
    return [
      for (final foods in foodsByProfile)
        [
          for (final food in foods.take(maxFoodsPerProfile))
            ?_asOffered(food, publicFoods),
        ],
    ];
  }

  /// What another profile may see of [food], or null for nothing.
  ///
  /// Never the logged copy: the person may have renamed it, changed its
  /// values or added a photo. Instead the same food as every profile on the
  /// device can already find it: a custom food or recipe from the shared
  /// libraries, a database food from the shared product cache. One that is
  /// in none of them, such as a quick entry never saved, exists only in that
  /// person's log and stays there.
  MealEntity? _asOffered(
    MealDBO food,
    Map<(MealSourceDBO, String?), MealDBO> publicFoods,
  ) {
    final key = food.code ?? food.name;
    if (key == null) return null;
    if (food.source == MealSourceDBO.recipe) {
      return _recipes.getRecipeById(key)?.toMealEntity();
    }
    final publicFood = publicFoods[(food.source, key)];
    return publicFood == null ? null : MealEntity.fromMealDBO(publicFood);
  }

  /// The identity Recent already goes by.
  static String? _keyOf(MealEntity food) => food.code ?? food.name;

  /// One from each list, then the next from each, until all are used up.
  static List<MealEntity> _inTurns(List<List<MealEntity>> lists) {
    final longest = lists.fold(0, (max, l) => l.length > max ? l.length : max);
    return [
      for (var i = 0; i < longest; i++)
        for (final list in lists)
          if (i < list.length) list[i],
    ];
  }
}
