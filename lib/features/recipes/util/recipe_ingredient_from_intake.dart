import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';

/// A logged food as an ingredient of a new recipe (#843), in the amount it
/// was logged with.
///
/// An entry stores grams or millilitres whatever unit was typed, so that is
/// the ingredient's weight as it stands. Only the amount shown beside it goes
/// back to the typed unit, and only to one the ingredient sheet offers for the
/// food: its dropdown fails on any other.
RecipeIngredientEntity recipeIngredientFromIntake(IntakeEntity intake) {
  final meal = intake.meal;
  final base = intake.amount.isFinite ? intake.amount : 0.0;
  final servingQuantity = meal.servingQuantity ?? 0;
  final typedVolume = const {'ml', 'fl.oz', 'fl oz'}.contains(intake.unit);
  final baseUnit = meal.isLiquid || (typedVolume && !meal.isSolid) ? 'ml' : 'g';

  var (amount, unit) = switch (intake.unit) {
    'serving' when servingQuantity > 0 => (base / servingQuantity, 'serving'),
    'oz' when !meal.isLiquid => (UnitCalc.gToOz(base), 'oz'),
    'fl.oz' || 'fl oz' when !meal.isSolid => (UnitCalc.mlToFlOz(base), 'fl.oz'),
    _ => (base, baseUnit),
  };
  // The sheet takes two decimals and works the weight out from them again.
  // Where they cannot hold the amount, that would change the weight.
  if ((amount - _twoDecimals(amount)).abs() > 1e-4) {
    (amount, unit) = (base, baseUnit);
  }
  return RecipeIngredientEntity(
    snapshotMeal: meal,
    amount: _twoDecimals(amount),
    unit: unit,
    convertedAmountG: base,
  );
}

double _twoDecimals(double value) => double.parse(value.toStringAsFixed(2));
