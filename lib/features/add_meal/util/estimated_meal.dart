import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

/// The food an accepted estimate is logged as, marked by its source.
///
/// A stated weight or volume becomes ordinary per-100 values, so changing
/// the amount scales them. A bare count has no weight, and none is invented:
/// one serving takes the place of 100 units, which is how Quick Add stores
/// an entry, and [MealEntity.isCountedEstimate] keeps that 100 off the
/// screen.
///
/// Everything but energy and the three macros stays null, which the app
/// reads as unknown.
MealEntity estimatedMeal(ParsedMealItem food, MealEstimate estimate) {
  final base = statedBaseAmount(food);
  final per100 = 100 / (base ?? 100 * (food.quantity ?? 1));
  return MealEntity(
    code: IdGenerator.getUniqueID(),
    name: food.query,
    url: null,
    mealQuantity: null,
    mealUnit: switch (food.unit) {
      'g' || 'oz' => 'g',
      'ml' || 'fl.oz' => 'ml',
      _ => 'gml',
    },
    servingQuantity: base == null ? MealEntity.countedEstimateServing : null,
    servingUnit: base == null ? 'gml' : null,
    servingSize: null,
    nutriments: MealNutrimentsEntity(
      energyKcal100: estimate.kcal * per100,
      carbohydrates100: estimate.carbs * per100,
      fat100: estimate.fat * per100,
      proteins100: estimate.protein * per100,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceEntity.aiEstimate,
  );
}
