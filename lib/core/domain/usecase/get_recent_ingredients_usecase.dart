import 'package:collection/collection.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/utils/barcode_validator.dart';
import 'package:opennutritracker/core/utils/json_import_units.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

/// The foods the recipe ingredient picker offers under Recent: the ones
/// this profile logged, plus the ones the saved recipes already use, so a
/// food added to one recipe is one tap away when building the next (#516).
///
/// Only the picker reads this. The add-meal Recently list stays what was
/// eaten, so an ingredient never shows there just because a recipe uses it.
///
/// Built from data already on disk: the intake log and the recipes' own
/// ingredient copies. A recipe counts as used when it was last saved, and
/// deleting it drops the foods only it used. Recipes are the library every
/// profile shares, while the logged foods are the active profile's own.
class GetRecentIngredientsUsecase {
  final GetIntakeUsecase _getIntakeUsecase;
  final RecipeRepository _recipeRepository;
  final CustomMealDataSource _customMealDataSource;

  GetRecentIngredientsUsecase(
    this._getIntakeUsecase,
    this._recipeRepository,
    this._customMealDataSource,
  );

  /// Most recently used first, each food once — keyed by barcode, or by
  /// name when it has none, the way the logged Recents are. A custom food
  /// also counts as the same one when its name, brand, energy and macros match:
  /// the recipe importers give every ingredient an id of its own, so a food
  /// in ten imported recipes would otherwise fill ten rows. So does a
  /// database food, which a shared recipe also gives an id of its own, unless
  /// its database or serving differs.
  Future<List<MealEntity>> getRecentIngredients() async {
    // A food removed from the add-meal Recently list (#1198) is still one
    // this profile logged, so the picker keeps offering it.
    final intakes = await _getIntakeUsecase.getRecentIntakeIncludingHidden();
    final library = {
      for (final meal in _customMealDataSource.getAllCustomMeals())
        meal.code ?? meal.name: meal,
    };
    final used = <({DateTime at, MealEntity meal})>[
      for (final intake in intakes) (at: intake.dateTime, meal: intake.meal),
      for (final recipe in _recipeRepository.getAllRecipes())
        for (final ingredient in recipe.ingredients)
          (at: recipe.updatedAt, meal: ingredient.snapshotMeal),
    ];
    // Stable, so one recipe's ingredients keep the order it lists them in.
    mergeSort(used, compare: (a, b) => b.at.compareTo(a.at));
    final seen = <Object>{};
    final offered = <MealEntity>[];
    for (final entry in used) {
      final code = entry.meal.code;
      if (!seen.add(
        code != null ? barcodeKey(code) : entry.meal.name ?? '',
      )) {
        continue;
      }
      final meal = _asItIsNow(entry.meal, library);
      // Not every nutrient: a shared recipe leaves out vitamins and minerals.
      final macros = (
        meal.nutriments.energyKcal100,
        meal.nutriments.carbohydrates100,
        meal.nutriments.fat100,
        meal.nutriments.proteins100,
      );
      final looks = switch (meal.source) {
        MealSourceEntity.custom => (meal.name, meal.brands, macros),
        MealSourceEntity.fdc => (
          meal.name,
          meal.brands,
          macros,
          meal.backendSource,
          meal.servingQuantity,
          meal.isCountedInServings,
        ),
        _ => null,
      };
      if (looks != null && !seen.add(looks)) continue;
      offered.add(meal);
    }
    return offered;
  }

  /// A recipe or custom meal is offered as its library has it now, like a
  /// logged recipe (#1276) or a favourite; a deleted one keeps the copy
  /// that was stored. Any other food is offered as it was stored, since
  /// that copy is what the recipe was built with even when its source is
  /// gone.
  MealEntity _asItIsNow(MealEntity meal, Map<String?, MealDBO> library) {
    if (meal.source == MealSourceEntity.custom) {
      final current = library[meal.code ?? meal.name];
      if (current != null) return MealEntity.fromMealDBO(current);
      // A recipe can still hold a food the JSON import stored per oz.
      return JsonImportUnits.convert(meal, stored: true)?.meal ?? meal;
    }
    if (meal.source != MealSourceEntity.recipe || meal.code == null) {
      return meal;
    }
    return _recipeRepository.getRecipeById(meal.code!)?.toMealEntity() ?? meal;
  }
}
