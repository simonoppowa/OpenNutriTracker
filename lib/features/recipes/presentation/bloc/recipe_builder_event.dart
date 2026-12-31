part of 'recipe_builder_bloc.dart';

sealed class RecipeBuilderEvent extends Equatable {
  const RecipeBuilderEvent();

  @override
  List<Object?> get props => [];
}

class InitializeBuilderEvent extends RecipeBuilderEvent {
  final RecipeEntity? existing;

  /// What a new recipe starts with (#843).
  final List<RecipeIngredientEntity> ingredients;
  const InitializeBuilderEvent({this.existing}) : ingredients = const [];
  const InitializeBuilderEvent.withIngredients(this.ingredients)
    : existing = null;

  @override
  List<Object?> get props => [existing, ingredients];
}

class UpdateNameEvent extends RecipeBuilderEvent {
  final String name;
  const UpdateNameEvent(this.name);

  @override
  List<Object?> get props => [name];
}

class UpdateDescriptionEvent extends RecipeBuilderEvent {
  final String description;
  const UpdateDescriptionEvent(this.description);

  @override
  List<Object?> get props => [description];
}

class UpdateServingsCountEvent extends RecipeBuilderEvent {
  final int? servingsCount;
  const UpdateServingsCountEvent(this.servingsCount);

  @override
  List<Object?> get props => [servingsCount];
}

class UpdateTagsEvent extends RecipeBuilderEvent {
  final List<String> tags;
  const UpdateTagsEvent(this.tags);

  @override
  List<Object?> get props => [tags];
}

class AddIngredientEvent extends RecipeBuilderEvent {
  final MealEntity meal;
  final double amount;
  final String unit;
  const AddIngredientEvent({
    required this.meal,
    required this.amount,
    required this.unit,
  });

  @override
  List<Object?> get props => [meal, amount, unit];
}

class UpdateIngredientEvent extends RecipeBuilderEvent {
  final int index;
  final double amount;
  final String unit;
  const UpdateIngredientEvent({
    required this.index,
    required this.amount,
    required this.unit,
  });

  @override
  List<Object?> get props => [index, amount, unit];
}

class RemoveIngredientEvent extends RecipeBuilderEvent {
  final int index;
  const RemoveIngredientEvent(this.index);

  @override
  List<Object?> get props => [index];
}

class UpdateTotalWeightEvent extends RecipeBuilderEvent {
  final double totalWeightG;
  const UpdateTotalWeightEvent(this.totalWeightG);

  @override
  List<Object?> get props => [totalWeightG];
}

/// Drops a manually entered total weight and goes back to the ingredient
/// sum, which then follows ingredient edits again.
class ResetTotalWeightEvent extends RecipeBuilderEvent {
  const ResetTotalWeightEvent();
}

class SaveRecipeEvent extends RecipeBuilderEvent {
  const SaveRecipeEvent();
}

class UpdateImagePathEvent extends RecipeBuilderEvent {
  // Relative slug under the app documents directory, or null to clear.
  final String? imagePath;
  const UpdateImagePathEvent(this.imagePath);

  @override
  List<Object?> get props => [imagePath];
}
