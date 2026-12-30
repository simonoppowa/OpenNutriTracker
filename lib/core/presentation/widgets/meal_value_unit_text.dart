import 'package:flutter/material.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';

class MealValueUnitText extends StatelessWidget {
  final double value;
  final MealEntity meal;
  final String? displayUnit;
  final bool usesImperialUnits;
  final TextStyle? textStyle;
  final String? prefix;

  const MealValueUnitText({
    super.key,
    required this.value,
    required this.meal,
    this.displayUnit,
    required this.usesImperialUnits,
    this.textStyle,
    this.prefix = '',
  });

  @override
  Widget build(BuildContext context) {
    // Only servings: there is no weight to show (#1751).
    if (meal.isCountedInServings) {
      final servings = value / MealEntity.countedServing;
      return Text(
        '$prefix${_formatValue(servings)} '
        '${S.of(context).measureUnitServing(servings)}',
        style: textStyle,
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
      );
    }
    final mealUnit = meal.mealUnit ?? 'gml';
    // Converted by the unit, never by its label: a language can call an
    // ounce "uncia", and 150 g then read "150 uncia".
    final convertedValue = _convertValue(
      value,
      mealUnit,
      displayUnit ?? _targetUnit(mealUnit),
    );
    final unitLabel = displayUnit ?? _unitLabel(context, mealUnit);

    return Text(
      '$prefix${_formatValue(convertedValue)} $unitLabel',
      style: textStyle,
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
    );
  }

  double _convertValue(double value, String fromUnit, String toUnit) {
    // If units are the same, no conversion needed
    if (fromUnit == toUnit) return value;

    // Convert to base unit first (g or ml)
    double baseValue = _convertToBaseUnit(value, fromUnit);

    // Then convert from base unit to target unit
    return _convertFromBaseUnit(baseValue, toUnit);
  }

  double _convertToBaseUnit(double value, String fromUnit) {
    switch (fromUnit) {
      case 'oz':
        return UnitCalc.ozToG(value);
      case 'fl oz' || 'fl.oz':
        return UnitCalc.flOzToMl(value);
      default:
        return value;
    }
  }

  double _convertFromBaseUnit(double value, String toUnit) {
    switch (toUnit) {
      case 'oz':
        return UnitCalc.gToOz(value);
      case 'fl oz' || 'fl.oz':
        return UnitCalc.mlToFlOz(value);
      default:
        return value;
    }
  }

  /// The unit an amount in [unit] is shown in, as a key for [_convertValue].
  String _targetUnit(String unit) => switch (unit) {
    'g' when usesImperialUnits => 'oz',
    'ml' when usesImperialUnits => 'fl.oz',
    _ => unit,
  };

  /// What [_targetUnit] is called in the user's language.
  String _unitLabel(BuildContext context, String unit) {
    switch (unit) {
      case 'g':
        return usesImperialUnits
            ? S.of(context).ozUnit
            : S.of(context).gramUnit;
      case 'ml':
        return usesImperialUnits
            ? S.of(context).flOzUnit
            : S.of(context).milliliterUnit;
      case 'gml':
        // Generic "per 100 g/ml" base unit; show the friendly label rather
        // than the raw token (which read as "100 gml" on cards).
        return S.of(context).gramMilliliterUnit;
      default:
        return unit;
    }
  }

  String _formatValue(double value) {
    final formattedValue = value.toStringAsFixed(2);
    return formattedValue.endsWith('.00')
        ? formattedValue.substring(0, formattedValue.length - 3)
        : formattedValue.endsWith('0')
            ? formattedValue.substring(0, formattedValue.length - 1)
            : formattedValue;
  }
}
