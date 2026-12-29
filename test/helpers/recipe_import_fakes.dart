import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

/// In-memory recipes for the tests of the recipe file import (#503).
class FakeRecipeRepository implements RecipeRepository {
  final List<RecipeEntity> recipes = [];
  bool failWrites = false;

  @override
  Future<void> saveRecipe(RecipeEntity recipe) async {
    if (failWrites) throw Exception('disk full');
    recipes.add(recipe);
  }

  @override
  List<RecipeEntity> getAllRecipes() => [...recipes];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

/// Answers a search from a fixed table and records what was asked.
class FakeResolver implements ResolveParsedMealsUseCase {
  final Map<String, MealEntity> foods;
  final Set<String> unsure;
  final List<String> queries = [];
  Object? error;

  FakeResolver(this.foods, {this.unsure = const {}});

  @override
  Future<List<ResolvedMealItem>> resolve(List<ParsedMealItem> items) async {
    queries.addAll(items.map((i) => i.query));
    if (error != null) throw error!;
    return [
      for (final item in items)
        ResolvedMealItem(
          parsed: item,
          candidates: [?foods[item.query]],
          selectedIndex: 0,
          confidence: unsure.contains(item.query) ? 0.2 : 1,
        ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

MealEntity importFood(
  String name, {
  required double? kcal,
  String unit = 'g',
  double? serving,
}) => MealEntity(
  code: name,
  name: name,
  url: null,
  mealQuantity: null,
  mealUnit: unit,
  servingQuantity: serving,
  servingUnit: null,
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
  source: MealSourceEntity.fdc,
);
