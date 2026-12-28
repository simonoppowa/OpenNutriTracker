import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/meal_detail/util/meal_quantity_converter.dart';

/// The amount in [toUnit] that weighs what [text] in [fromUnit] does, so
/// changing the unit keeps the amount of food: 180 g becomes 1 serving of
/// 180 g, not 180 servings.
///
/// Rounded to the two decimals the quantity field takes, and no coarser: at
/// a tenth, 10 g of a 180 g serving would become 0.1 serving, which is 18 g.
/// An amount is never rounded down to nothing. Null when [text] is not an
/// amount, when [toUnit] is the unit it is already in, or when [toUnit]
/// weighs nothing for [meal].
String? amountInUnit(
  String text,
  String fromUnit,
  String toUnit,
  MealEntity meal,
) {
  if (fromUnit == toUnit) return null;
  final quantity = double.tryParse(text.trim().replaceAll(',', '.'));
  if (quantity == null || quantity <= 0) return null;
  final base = convertQuantityToBaseUnit(quantity, fromUnit, meal);
  final perOne = convertQuantityToBaseUnit(1, toUnit, meal);
  if (perOne <= 0) return null;
  var rounded = (base / perOne * 100).round() / 100;
  // Too little to round: the field's smallest step, never zero.
  if (rounded <= 0) rounded = 0.01;
  return rounded == rounded.roundToDouble()
      ? rounded.toInt().toString()
      : rounded.toString();
}
