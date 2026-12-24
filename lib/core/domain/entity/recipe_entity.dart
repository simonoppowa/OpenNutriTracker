import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

class RecipeEntity extends Equatable {
  final String id;
  final String name;
  final String? description;
  final List<RecipeIngredientEntity> ingredients;
  final double totalWeightG;
  final MealNutrimentsEntity aggregatedNutrimentsPer100;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int? servingsCount;
  // Free-text categorization. Empty list = uncategorized. Stored on the
  // entity as non-nullable for ergonomics; the DBO carries a nullable list
  // for backwards compat with older saved records.
  final List<String> tags;
  // Relative slug (e.g. `recipe_images/<id>.webp`) under the app's private
  // documents directory. Null when no photo has been attached. Callers
  // resolve the absolute path via `path_provider` at read/write time so
  // we never persist a stale sandbox-specific prefix.
  final String? imagePath;

  const RecipeEntity({
    required this.id,
    required this.name,
    required this.description,
    required this.ingredients,
    required this.totalWeightG,
    required this.aggregatedNutrimentsPer100,
    required this.createdAt,
    required this.updatedAt,
    required this.servingsCount,
    this.tags = const [],
    this.imagePath,
  });

  factory RecipeEntity.fromDBO(RecipeDBO dbo) {
    return RecipeEntity(
      id: dbo.id,
      name: dbo.name,
      description: dbo.description,
      ingredients:
          dbo.ingredients.map(RecipeIngredientEntity.fromDBO).toList(),
      totalWeightG: dbo.totalWeightG,
      aggregatedNutrimentsPer100: MealNutrimentsEntity.fromMealNutrimentsDBO(
        dbo.aggregatedNutrimentsPer100,
      ),
      createdAt: dbo.createdAt,
      updatedAt: dbo.updatedAt,
      servingsCount: dbo.servingsCount,
      tags: dbo.tags ?? const [],
      imagePath: dbo.imagePath,
    );
  }

  RecipeDBO toDBO() {
    return RecipeDBO(
      id: id,
      name: name,
      description: description,
      ingredients: ingredients.map((i) => i.toDBO()).toList(),
      totalWeightG: totalWeightG,
      aggregatedNutrimentsPer100:
          MealNutrimentsDBO.fromProductNutrimentsEntity(
        aggregatedNutrimentsPer100,
      ),
      createdAt: createdAt,
      updatedAt: updatedAt,
      servingsCount: servingsCount,
      tags: tags.isEmpty ? null : tags,
      imagePath: imagePath,
    );
  }

  /// Whether [totalWeightG] is a sum that holds the placeholder weight of an
  /// ingredient counted in servings (#1751), and so not a weight. A weight the
  /// user typed in differs from the sum.
  bool get isWeightUnknown {
    if (!ingredients.any((i) => i.snapshotMeal.isCountedInServings)) {
      return false;
    }
    final sum = ingredients.fold<double>(0, (g, i) => g + i.convertedAmountG);
    return (totalWeightG - sum).abs() <= 0.001;
  }

  /// The recipe as a food counted in servings: the values of one serving, or
  /// of the whole recipe when it has no number of servings.
  MealEntity _toMealInServings(int servings) => MealEntity(
    code: id,
    name: name,
    url: null,
    mealQuantity: null,
    mealUnit: 'gml',
    servingQuantity: MealEntity.countedServing,
    servingUnit: MealEntity.countedServingUnit,
    servingSize: null,
    nutriments: aggregatedNutrimentsPer100.scaledBy(
      totalWeightG / servings / MealEntity.countedServing,
    ),
    source: MealSourceEntity.recipe,
  );

  // Adapts the recipe to a MealEntity so it slots into the existing search
  // results, MealDetailScreen, and IntakeDBO snapshot pipeline with no
  // special-case branches downstream. When `servingsCount` is set, the
  // returned MealEntity exposes serving values so the unit dropdown offers
  // "serving" alongside grams.
  MealEntity toMealEntity() {
    final hasServings = servingsCount != null && servingsCount! > 0;
    if (isWeightUnknown) return _toMealInServings(hasServings ? servingsCount! : 1);
    return MealEntity(
      code: id,
      name: name,
      brands: null,
      thumbnailImageUrl: null,
      mainImageUrl: null,
      url: null,
      mealQuantity: totalWeightG.toString(),
      mealUnit: 'g',
      servingQuantity: hasServings ? totalWeightG / servingsCount! : null,
      servingUnit: hasServings ? 'g' : null,
      servingSize: hasServings ? '$servingsCount servings' : null,
      nutriments: aggregatedNutrimentsPer100,
      source: MealSourceEntity.recipe,
    );
  }

  RecipeEntity copyWith({
    String? id,
    String? name,
    String? description,
    List<RecipeIngredientEntity>? ingredients,
    double? totalWeightG,
    MealNutrimentsEntity? aggregatedNutrimentsPer100,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? servingsCount,
    List<String>? tags,
    String? imagePath,
    bool clearServingsCount = false,
    bool clearDescription = false,
    bool clearImagePath = false,
  }) {
    return RecipeEntity(
      id: id ?? this.id,
      name: name ?? this.name,
      description: clearDescription ? null : (description ?? this.description),
      ingredients: ingredients ?? this.ingredients,
      totalWeightG: totalWeightG ?? this.totalWeightG,
      aggregatedNutrimentsPer100:
          aggregatedNutrimentsPer100 ?? this.aggregatedNutrimentsPer100,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      servingsCount:
          clearServingsCount ? null : (servingsCount ?? this.servingsCount),
      tags: tags ?? this.tags,
      imagePath: clearImagePath ? null : (imagePath ?? this.imagePath),
    );
  }

  @override
  List<Object?> get props => [
        id,
        name,
        description,
        ingredients,
        totalWeightG,
        aggregatedNutrimentsPer100,
        createdAt,
        updatedAt,
        servingsCount,
        tags,
        imagePath,
      ];
}
