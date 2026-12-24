import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';

// The whole package as an amount to log: "1 package (42 g)" (#1755).
//
// It is a choice in the unit dropdown and on the "To log" list, never a
// stored unit: the vocabulary of the diary, the export and the QR code is
// closed. `storedUnit` takes the suffix off, so a package is logged as its
// weight ("42 g") and reads the same everywhere.
const _suffix = '#package';

/// The largest package that is probably eaten at once, so that a food without
/// a serving size opens on it rather than on 100 g.
const maxSinglePortionGrams = 100.0;
const maxSinglePortionMilliliters = 330.0;

/// The dropdown value for one package of [meal]: its own g or ml, marked.
String packageUnitFor(MealEntity meal) => '${meal.mealUnit}$_suffix';

bool isPackageUnit(String unit) => unit.endsWith(_suffix);

/// What one package of [meal] weighs in g or ml, or null when there is none to
/// offer.
///
/// Only Open Food Facts says how much a package holds. A custom food or a
/// recipe keeps the size of its own form there, and a backend record a text.
/// A package that is exactly one serving is offered as the serving already.
double? packageAmountOf(MealEntity meal) {
  if (meal.source != MealSourceEntity.off) return null;
  if (meal.mealUnit != 'g' && meal.mealUnit != 'ml') return null;
  final amount = meal.mealQuantity?.toLenientDoubleOrNull();
  // Two decimals are what the label shows; less would read as nothing.
  if (amount == null || amount < 0.01) return null;
  final serving = meal.scalableServingQuantity;
  if (serving != null && (serving - amount).abs() < 0.05) return null;
  return amount;
}

/// Whether [meal] opens on one package: it has no serving size that says how
/// much is eaten, and the package is small enough to be one portion.
///
/// The weight covers the whole package, so a box of six bars is one package
/// too. The limit is what keeps it from being the default.
bool opensOnPackage(MealEntity meal) {
  final amount = packageAmountOf(meal);
  if (amount == null || (meal.scalableServingQuantity ?? 0) > 0) return false;
  return amount <=
      (meal.isLiquid ? maxSinglePortionMilliliters : maxSinglePortionGrams);
}

/// "1 package (42 g)", with the weight in oz or fl oz for imperial users, or
/// null when [meal] has no package to offer.
String? packageLabelFor(
  S s,
  MealEntity meal, {
  required bool usesImperialUnits,
}) {
  final amount = packageAmountOf(meal);
  if (amount == null) return null;
  final (value, unit) = switch ((meal.isLiquid, usesImperialUnits)) {
    (true, true) => (UnitCalc.mlToFlOz(amount), s.flOzUnit),
    (true, false) => (amount, s.milliliterUnit),
    (false, true) => (UnitCalc.gToOz(amount), s.ozUnit),
    (false, false) => (amount, s.gramUnit),
  };
  final rounded = (value * 100).round() / 100;
  final text = rounded == rounded.roundToDouble()
      ? rounded.toStringAsFixed(0)
      : rounded.toString();
  return '1 ${s.measureUnitPackage(1)} ($text $unit)';
}
