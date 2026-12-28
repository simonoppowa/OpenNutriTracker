import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/util/recipe_ingredient_from_intake.dart';

/// #843: a logged food as an ingredient of a new recipe.
IntakeEntity _logged(
  double amount,
  String unit, {
  String? mealUnit = 'g',
  double? servingQuantity,
  String? servingSize,
  double? kcal100 = 200,
  MealSourceEntity source = MealSourceEntity.custom,
}) => IntakeEntity(
  id: 'intake',
  unit: unit,
  amount: amount,
  type: IntakeTypeEntity.lunch,
  dateTime: DateTime(2026, 5, 4, 12),
  meal: MealEntity(
    code: 'food',
    name: 'Food',
    url: null,
    mealQuantity: null,
    mealUnit: mealUnit,
    servingQuantity: servingQuantity,
    servingUnit: null,
    servingSize: servingSize,
    nutriments: MealNutrimentsEntity(
      energyKcal100: kcal100,
      carbohydrates100: null,
      fat100: null,
      proteins100: null,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: source,
  ),
);

void main() {
  (double, String, double) of(IntakeEntity intake) {
    final ingredient = recipeIngredientFromIntake(intake);
    expect(ingredient.snapshotMeal, same(intake.meal));
    return (ingredient.amount, ingredient.unit, ingredient.convertedAmountG);
  }

  test('a food logged by weight or volume keeps its amount', () {
    expect(of(_logged(150, 'g')), (150, 'g', 150));
    expect(of(_logged(250, 'ml', mealUnit: 'ml')), (250, 'ml', 250));
  });

  test('a food logged in servings stays in servings', () {
    expect(of(_logged(60, 'serving', servingQuantity: 30)), (2, 'serving', 60));
  });

  test('a serving the editor could not weigh becomes a weight', () {
    // Open Food Facts gave the weight as text only (#629).
    expect(of(_logged(30, 'serving', servingSize: '1 slice (30 g)')), (
      30,
      'g',
      30,
    ));
    expect(of(_logged(30, 'serving', servingQuantity: 0)), (30, 'g', 30));
  });

  test('ounces stay ounces, stored as grams or millilitres', () {
    expect(of(_logged(113.398, 'oz')), (4, 'oz', 113.398));
    expect(of(_logged(236.588, 'fl.oz', mealUnit: 'ml')), (
      8,
      'fl.oz',
      236.588,
    ));
  });

  test('the unit is always one the ingredient sheet offers', () {
    // A Quick Add, stored as 100 g/ml.
    expect(of(_logged(100, 'g', mealUnit: 'gml', servingSize: '')), (
      100,
      'g',
      100,
    ));
    expect(of(_logged(80, 'g/ml', mealUnit: null)), (80, 'g', 80));
    // Either unit fits a food that is not known to be solid or liquid.
    expect(of(_logged(250, 'ml', mealUnit: null)), (250, 'ml', 250));
    expect(of(_logged(250, 'ml', mealUnit: 'gml')), (250, 'ml', 250));
    expect(of(_logged(80, 'ml')), (80, 'g', 80));
    expect(of(_logged(80, 'gml', mealUnit: 'ml')), (80, 'ml', 80));
    expect(of(_logged(80, 'g', mealUnit: 'l')), (80, 'ml', 80));
    expect(of(_logged(80, 'oz', mealUnit: 'ml')), (80, 'ml', 80));
    expect(of(_logged(80, 'fl.oz')), (80, 'g', 80));
    expect(of(_logged(80, '')), (80, 'g', 80));
  });

  test('the shown amount is short, the stored weight exact', () {
    expect(of(_logged(33.333333, 'g')), (33.33, 'g', 33.333333));
  });

  test('an amount two decimals cannot hold in its unit becomes a weight', () {
    // A cup of 240 g, logged as a portion of a food with a 38 g serving.
    expect(of(_logged(240, 'serving', servingQuantity: 38)), (240, 'g', 240));
    // Edited to a weight since: 0.08 servings would be 96 g.
    expect(of(_logged(100, 'serving', servingQuantity: 1200)), (100, 'g', 100));
    expect(of(_logged(100, 'oz')), (100, 'g', 100));
    // What was typed with two decimals stays.
    expect(of(_logged(22.8, 'serving', servingQuantity: 38)), (
      0.6,
      'serving',
      22.8,
    ));
  });

  test('an amount that is not a number counts as 0', () {
    expect(of(_logged(double.nan, 'g')), (0, 'g', 0));
    expect(of(_logged(double.infinity, 'serving', servingQuantity: 30)), (
      0,
      'serving',
      0,
    ));
  });

  test('the recipe has the energy of the meal, and unknown stays unknown', () {
    final intakes = [
      _logged(33.333333, 'g'),
      _logged(45, 'serving', servingQuantity: 30, kcal100: 90),
      _logged(5, 'g', kcal100: null),
    ];
    final recipe = ComputeRecipeNutritionUseCase().compute(
      intakes.map(recipeIngredientFromIntake).toList(),
    );

    final mealKcal = intakes.fold<double>(0, (sum, i) => sum + i.totalKcal);
    expect(
      recipe.perHundredG.energyKcal100! * recipe.totalWeightG / 100,
      closeTo(mealKcal, 1e-9),
    );
    expect(recipe.perHundredG.proteins100, isNull);
  });
}
