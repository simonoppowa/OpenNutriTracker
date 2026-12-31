import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/util/package_portion.dart';

/// The amount [meal] is offered with before the user picks one: what the
/// detail screen opens on, and what the + on a search result adds.
///
/// One serving where the food has one the app can scale, or one small package
/// (#1755); otherwise 100 g/ml, or 1 oz/fl oz in imperial for a food that has
/// those units. A user who prefers raw units (#1126) always gets the latter,
/// except for a food counted in servings, which has no weight (#1751).
({String unit, double quantity}) defaultAmountOf(
  MealEntity meal, {
  required bool usesImperialUnits,
  required bool defaultToRawFoodUnits,
}) {
  if (!defaultToRawFoodUnits || meal.isCountedInServings) {
    if (opensOnPackage(meal)) return (unit: packageUnitFor(meal), quantity: 1);
    // `scalableServingQuantity`, not `hasServingValues` (#629): the latter is
    // true for a record whose serving is unparseable text, and nothing can
    // scale those — they defaulted to "1 serving" and logged 1 g.
    if ((meal.scalableServingQuantity ?? 0) > 0) {
      return (unit: UnitDropdownItem.serving.toString(), quantity: 1);
    }
  }
  final unit = switch ((meal.isLiquid, meal.isSolid)) {
    (true, _) =>
      usesImperialUnits ? UnitDropdownItem.flOz : UnitDropdownItem.ml,
    (_, true) => usesImperialUnits ? UnitDropdownItem.oz : UnitDropdownItem.g,
    _ => UnitDropdownItem.gml,
  };
  // 1 means an ounce. A food with neither unit, such as a Quick Add entry, is
  // in g/ml either way, where 1 is a hundredth of it (#1295).
  final inOunces = usesImperialUnits && unit != UnitDropdownItem.gml;
  return (unit: unit.toString(), quantity: inOunces ? 1 : 100);
}
