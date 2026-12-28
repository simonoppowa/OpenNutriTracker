import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

/// The shares of a package a quick snack can be, in eighths (#1677).
const packageShareLabels = {
  1: '⅛',
  2: '¼',
  3: '⅜',
  4: '½',
  5: '⅝',
  6: '¾',
  7: '⅞',
  8: '1',
};

/// The most the food screen accepts as one amount (#210).
const _maxAmount = 10000.0;

/// What the whole package of [meal] weighs in g or ml, or null when the
/// record does not say.
///
/// Only Open Food Facts carries a package weight. A custom food or a recipe
/// keeps the size of its own form in that field.
double? packageWeightOf(MealEntity meal) {
  if (meal.source != MealSourceEntity.off) return null;
  if (meal.mealUnit != 'g' && meal.mealUnit != 'ml') return null;
  final weight = meal.mealQuantity?.toLenientDoubleOrNull();
  return weight == null || weight < 0.01 ? null : weight;
}

/// How much [eighths] of the package of [meal] is, in the meal's own g or ml,
/// or null when it cannot be logged without asking: the weight is unknown,
/// the food lacks a value the food screen requires (#1474), or the amount is
/// one that screen refuses.
///
/// Rounded to the two decimals the confirmation shows, so that the diary
/// holds the same number.
double? snackAmountOf(MealEntity meal, int eighths) {
  if (meal.missingRequiredNutrients.isNotEmpty) return null;
  final weight = packageWeightOf(meal);
  if (weight == null) return null;
  final amount = (weight * eighths / 8).roundToPrecision(2);
  return amount <= 0 || amount > _maxAmount ? null : amount;
}
