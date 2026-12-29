import 'package:flutter/widgets.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The values at least one of [ingredients] does not have. The recipe counts
/// each as 0, so its total for them can be too low.
///
/// Not [MealEntity.missingRequiredNutrients]: that accepts a macro left out of
/// the user's own food, and the total lacks it all the same.
List<RequiredNutrient> missingRecipeValues(
  Iterable<RecipeIngredientEntity> ingredients,
) {
  final foods = ingredients.map((i) => i.snapshotMeal.nutriments);
  return [
    if (foods.any((n) => n.energyKcal100 == null)) RequiredNutrient.energy,
    if (foods.any((n) => n.carbohydrates100 == null))
      RequiredNutrient.carbohydrates,
    if (foods.any((n) => n.fat100 == null)) RequiredNutrient.fat,
    if (foods.any((n) => n.proteins100 == null)) RequiredNutrient.protein,
  ];
}

/// Names the [missing] values the way the food page does (#1474), with energy
/// in the unit the user reads it in.
String missingRecipeValuesText(
  BuildContext context,
  List<RequiredNutrient> missing,
) {
  final s = S.of(context);
  return s.missingProductInfoFields(
    [
      for (final nutrient in missing)
        switch (nutrient) {
          RequiredNutrient.energy => s.energyInUnitLabel(
            EnergyDisplay.unitLabel(context),
          ),
          RequiredNutrient.carbohydrates => s.carbohydrateLabel,
          RequiredNutrient.fat => s.fatLabel,
          RequiredNutrient.protein => s.proteinLabel,
        },
    ].join(', '),
  );
}
