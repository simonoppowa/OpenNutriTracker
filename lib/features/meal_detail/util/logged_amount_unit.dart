import 'dart:math';

import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/utils/serving_label_localizer.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/util/portion_unit.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/util/meal_quantity_converter.dart';
import 'package:opennutritracker/generated/l10n.dart';

final _serving = UnitDropdownItem.serving.toString();

/// The units a logged [intake] can be changed in: the food's serving when it
/// has one that scales, then its weight or volume.
///
/// The weight follows the user's food units, as the diary row does. An entry
/// logged in ounces by someone who otherwise uses grams offers both. A food
/// still stored in a unit the app does not know has only that one, and a food
/// without a weight only its serving (#1751).
List<String> unitsForLogged(
  IntakeEntity intake, {
  required bool usesImperialUnits,
}) {
  final meal = intake.meal;
  final imported = _importedUnit(meal);
  if (imported != null) return [imported];
  if (meal.isCountedInServings) return [_serving];
  final logged = storedUnit(intake.unit);
  final weight = _weightUnit(meal, usesImperialUnits);
  return [
    if (_scalesByServing(meal)) _serving,
    weight,
    if (logged != weight && _isImperial(logged) && _fits(meal, logged)) logged,
  ];
}

/// Which of [unitsForLogged] the amount opens in: the one it was logged in.
///
/// A serving entry opens as its weight when the weight is not a count of the
/// food's serving in two decimals. That is a portion the diary does not store
/// ("1 cup" of a food whose serving is a slice), or a weight typed over a
/// serving in an older version, and "2.38 servings" is neither. Such a portion
/// that happens to be a count, 240 g of 25 g slices, can't be told from 9.6
/// servings and opens as those.
String openingUnitForLogged(
  IntakeEntity intake, {
  required bool usesImperialUnits,
}) {
  final units = unitsForLogged(intake, usesImperialUnits: usesImperialUnits);
  if (units.length == 1) return units.single;
  final logged = storedUnit(intake.unit);
  final weight = _weightUnit(intake.meal, usesImperialUnits);
  if (!units.contains(logged)) return weight;
  if (logged != _serving) return logged;
  final count = _round(amountInUnit(intake.amount, _serving, intake.meal));
  final roundTrip = convertQuantityToBaseUnit(count, _serving, intake.meal);
  return (roundTrip - intake.amount).abs() < 0.005 ? _serving : weight;
}

/// [quantity] of [unit] as the diary stores it: in grams or millilitres, or in
/// the unit [meal] was imported in.
double storedAmount(double quantity, String unit, MealEntity meal) =>
    unit == _importedUnit(meal)
    ? quantity
    : convertQuantityToBaseUnit(quantity, unit, meal);

/// [stored], an amount as the diary stores it, counted in [unit]: the inverse
/// of [storedAmount].
double amountInUnit(double stored, String unit, MealEntity meal) =>
    stored / storedAmount(1, unit, meal);

/// Two decimals at most, the precision the amount fields accept, and none
/// that say nothing: 2, 0.5, 2.96.
String formatAmountInUnit(double value) {
  final rounded = _round(value);
  return rounded == rounded.roundToDouble()
      ? rounded.toStringAsFixed(0)
      : rounded.toString();
}

/// How [unit] reads in the unit field. A serving carries the food's own name
/// for it, "1 bar (42 g)" or just "1 bar", as on the food's page, and its
/// weight when it has no name that fits.
String loggedUnitLabel(
  S s,
  String unit,
  MealEntity meal, {
  required bool usesImperialUnits,
}) {
  // As pasted, and as the diary row shows it.
  if (unit == _importedUnit(meal)) return unit;
  return switch (UnitDropdownItem.g.fromString(unit)) {
    UnitDropdownItem.g => s.gramUnit,
    UnitDropdownItem.ml => s.milliliterUnit,
    UnitDropdownItem.gml => s.gramMilliliterUnit,
    UnitDropdownItem.oz => s.ozUnit,
    UnitDropdownItem.flOz => s.flOzUnit,
    UnitDropdownItem.serving => _servingLabel(s, meal, usesImperialUnits),
  };
}

String _servingLabel(S s, MealEntity meal, bool usesImperialUnits) {
  if (meal.isCountedInServings) return s.servingLabel;
  final size = meal.servingSize?.trim() ?? '';
  // A recipe's serving is stored as how many it makes ("4 servings"), which
  // beside a quantity would read as the whole pot.
  final weight = convertQuantityToBaseUnit(1, _serving, meal);
  final named =
      size.isNotEmpty &&
      meal.source != MealSourceEntity.recipe &&
      _statesWeight(meal, weight);
  final unit = meal.isLiquid
      ? s.milliliterUnit
      : meal.isSolid
      ? s.gramUnit
      : s.gramMilliliterUnit;
  final label = named
      ? localizeServingLabel(s, size)
      : '${s.servingLabel} (${formatAmountInUnit(weight)} $unit)';
  return usesImperialUnits ? imperialServingLabel(s, label) : label;
}

/// Whether the weight in [meal]'s serving label, if it gives one, is
/// [weight]. Labels round, "1 oz (28 g)" for 28.35 g; one that is further off
/// was left over when the food's serving was edited.
bool _statesWeight(MealEntity meal, double weight) {
  final stated = meal.servingSizeFigure;
  return stated == null || (stated - weight).abs() <= max(0.5, weight * 0.02);
}

/// The unit a food pasted as JSON into an older version came in, when the app
/// cannot place it: "bunch". Null for every other food. The import converts
/// every unit now, and `JsonImportUnitRepair` the older foods in a unit it
/// knows.
///
/// Such a food keeps the amount as pasted, 2 for 2 bunches, and the nutrients
/// per 100 of that unit, so neither may be converted. It is known by being a
/// custom food: the app's own form offers only [_formUnits], and a product
/// from a database, whose unit may be "oz", is stored in grams.
String? _importedUnit(MealEntity meal) {
  final unit = meal.mealUnit;
  if (meal.source != MealSourceEntity.custom || unit == null || unit.isEmpty) {
    return null;
  }
  return _formUnits.contains(unit) ? null : unit;
}

const _formUnits = {'g', 'ml', 'g/ml', 'gml'};

bool _scalesByServing(MealEntity meal) {
  if (meal.scalableServingQuantity == null) return false;
  final weight = convertQuantityToBaseUnit(1, _serving, meal);
  return weight.isFinite && weight > 0;
}

String _weightUnit(MealEntity meal, bool usesImperialUnits) {
  final item = meal.isLiquid
      ? (usesImperialUnits ? UnitDropdownItem.flOz : UnitDropdownItem.ml)
      : meal.isSolid
      ? (usesImperialUnits ? UnitDropdownItem.oz : UnitDropdownItem.g)
      : UnitDropdownItem.gml;
  return item.toString();
}

bool _isImperial(String unit) =>
    unit == UnitDropdownItem.oz.toString() ||
    unit == UnitDropdownItem.flOz.toString();

/// Whether [unit], an imperial one, measures what [meal] is: a food that is
/// neither solid nor liquid by its record takes either.
bool _fits(MealEntity meal, String unit) =>
    unit == UnitDropdownItem.oz.toString() ? !meal.isLiquid : !meal.isSolid;

double _round(double value) {
  final hundredths = value * 100;
  return hundredths.isFinite ? hundredths.round() / 100 : value;
}
