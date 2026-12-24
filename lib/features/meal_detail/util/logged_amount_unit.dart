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
/// logged in ounces by someone who otherwise uses grams offers both.
List<String> unitsForLogged(
  IntakeEntity intake, {
  required bool usesImperialUnits,
}) {
  final meal = intake.meal;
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
/// serving in an older version, and "2.38 servings" is neither.
String openingUnitForLogged(
  IntakeEntity intake, {
  required bool usesImperialUnits,
}) {
  final units = unitsForLogged(intake, usesImperialUnits: usesImperialUnits);
  final logged = storedUnit(intake.unit);
  final weight = _weightUnit(intake.meal, usesImperialUnits);
  if (!units.contains(logged)) return weight;
  if (logged != _serving) return logged;
  final count = _round(amountInUnit(intake.amount, _serving, intake.meal));
  final roundTrip = convertQuantityToBaseUnit(count, _serving, intake.meal);
  return (roundTrip - intake.amount).abs() < 0.005 ? _serving : weight;
}

/// [baseAmount], in grams or millilitres, counted in [unit]: the inverse of
/// [convertQuantityToBaseUnit].
double amountInUnit(double baseAmount, String unit, MealEntity meal) =>
    baseAmount / convertQuantityToBaseUnit(1, unit, meal);

/// Two decimals at most, the precision the amount fields accept, and none
/// that say nothing: 2, 0.5, 2.96.
String formatAmountInUnit(double value) {
  final rounded = _round(value);
  return rounded == rounded.roundToDouble()
      ? rounded.toStringAsFixed(0)
      : rounded.toString();
}

/// How [unit] reads in the unit field. A serving carries the food's own name
/// for it and its weight, "1 bar (42 g)", as on the food's page.
String loggedUnitLabel(
  S s,
  String unit,
  MealEntity meal, {
  required bool usesImperialUnits,
}) => switch (UnitDropdownItem.g.fromString(unit)) {
  UnitDropdownItem.g => s.gramUnit,
  UnitDropdownItem.ml => s.milliliterUnit,
  UnitDropdownItem.gml => s.gramMilliliterUnit,
  UnitDropdownItem.oz => s.ozUnit,
  UnitDropdownItem.flOz => s.flOzUnit,
  UnitDropdownItem.serving => _servingLabel(s, meal, usesImperialUnits),
};

String _servingLabel(S s, MealEntity meal, bool usesImperialUnits) {
  final size = meal.servingSize?.trim() ?? '';
  // A recipe's serving is stored as how many it makes ("4 servings"), which
  // beside a quantity would read as the whole pot.
  final named = size.isNotEmpty && meal.source != MealSourceEntity.recipe;
  final weight = formatAmountInUnit(
    convertQuantityToBaseUnit(1, _serving, meal),
  );
  final unit = meal.isLiquid
      ? s.milliliterUnit
      : meal.isSolid
      ? s.gramUnit
      : s.gramMilliliterUnit;
  final label = named
      ? localizeServingLabel(s, size)
      : '${s.servingLabel} ($weight $unit)';
  return usesImperialUnits ? imperialServingLabel(s, label) : label;
}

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
