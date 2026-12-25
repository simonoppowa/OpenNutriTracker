import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/shared_recent_foods_data_source.dart';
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

  MixInSharedRecentFoodsUsecase(
    this._configRepository,
    this._sharedFoods,
    this._customMeals,
    this._recipes,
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
    final customMeals = {
      for (final meal in _customMeals.getAllCustomMeals())
        meal.code ?? meal.name: MealEntity.fromMealDBO(meal),
    };
    return [
      for (final foods in foodsByProfile)
        foods
            .map(
              (food) => _asOffered(MealEntity.fromMealDBO(food), customMeals),
            )
            .nonNulls
            .take(maxFoodsPerProfile)
            .toList(),
    ];
  }

  /// What another profile may see of [food], or null for nothing.
  ///
  /// Custom foods and recipes come from the libraries every profile has, as
  /// they are there now. One that is not there, such as a quick entry never
  /// saved or a food since deleted, exists only in that person's log and
  /// stays there. So does a photo they took of a database food.
  MealEntity? _asOffered(
    MealEntity food,
    Map<String?, MealEntity> customMeals,
  ) {
    final key = _keyOf(food);
    if (key == null) return null;
    return switch (food.source) {
      MealSourceEntity.custom => customMeals[key],
      MealSourceEntity.recipe => _recipes.getRecipeById(key)?.toMealEntity(),
      MealSourceEntity.off || MealSourceEntity.fdc => food.withoutLocalImage(),
      MealSourceEntity.unknown => null,
    };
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
