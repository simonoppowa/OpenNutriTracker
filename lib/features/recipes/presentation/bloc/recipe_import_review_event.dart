part of 'recipe_import_review_bloc.dart';

sealed class RecipeImportReviewEvent {
  const RecipeImportReviewEvent();
}

/// Starts the food search for the recipe's ingredients.
class SearchImportIngredientsEvent extends RecipeImportReviewEvent {
  const SearchImportIngredientsEvent();
}

class ChooseImportFoodEvent extends RecipeImportReviewEvent {
  final int index;
  final MealEntity meal;
  const ChooseImportFoodEvent(this.index, this.meal);
}

class SetImportAmountEvent extends RecipeImportReviewEvent {
  final int index;
  final double amount;
  final String unit;
  const SetImportAmountEvent(this.index, this.amount, this.unit);
}

/// The user looked at a flagged row and it is right as it is.
class ConfirmImportRowEvent extends RecipeImportReviewEvent {
  final int index;
  const ConfirmImportRowEvent(this.index);
}

class ToggleImportRowLeftOutEvent extends RecipeImportReviewEvent {
  final int index;
  const ToggleImportRowLeftOutEvent(this.index);
}

class SetImportServingsEvent extends RecipeImportReviewEvent {
  final int? servings;
  const SetImportServingsEvent(this.servings);
}

class SetImportServingWeightEvent extends RecipeImportReviewEvent {
  final double? weight;
  const SetImportServingWeightEvent(this.weight);
}

/// Switches between the matched foods and the file's own nutrition figures.
class SetImportNutritionSourceEvent extends RecipeImportReviewEvent {
  final bool useFileNutrition;
  const SetImportNutritionSourceEvent(this.useFileNutrition);
}

/// Saves the recipe. Without [asCopy] a recipe the user already has stops
/// the save and is asked about.
class SaveImportedRecipeEvent extends RecipeImportReviewEvent {
  /// Localized text that ends up in the recipe, supplied by the screen.
  final RecipeImportLabels labels;
  final bool asCopy;
  const SaveImportedRecipeEvent(this.labels, {this.asCopy = false});
}

class RecipeImportLabels {
  /// Heads the ingredients left out, in the recipe's description.
  final String notCounted;

  /// Heads the file's ingredient list when the file's figures are used.
  final String ingredientsInFile;

  /// Names the one ingredient that carries the file's figures.
  final String fileNutritionFood;

  /// Stands for an ingredient that held no text.
  final String unreadable;

  const RecipeImportLabels({
    required this.notCounted,
    required this.ingredientsInFile,
    required this.fileNutritionFood,
    required this.unreadable,
  });
}
