import 'package:flutter/widgets.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// Display-layer helpers for rendering energy values in kcal, kJ or Wh.
///
/// Internal storage stays in kcal everywhere. These helpers convert values
/// only when they are displayed.
class EnergyDisplay {
  /// Returns the localized energy unit suffix.
  static String unitLabel(BuildContext context) {
    final energyUnit = context.watch<EnergyUnitProvider>().energyUnit;
    return _unitLabel(context, energyUnit);
  }

  /// Same as [unitLabel], but reads the provider without subscribing.
  static String unitLabelStatic(BuildContext context) {
    final energyUnit = Provider.of<EnergyUnitProvider>(
      context,
      listen: false,
    ).energyUnit;
    return _unitLabel(context, energyUnit);
  }

  /// Returns the localized label for the selected energy unit.
  static String _unitLabel(BuildContext context, EnergyUnit energyUnit) {
    switch (energyUnit) {
      case EnergyUnit.kcal:
        return S.of(context).kcalLabel;
      case EnergyUnit.kJ:
        return S.of(context).kjLabel;
      case EnergyUnit.wh:
        return S.of(context).whLabel;
    }
  }

  /// Converts a stored kcal value into the currently selected display unit.
  static double convert(BuildContext context, double kcal) {
    final energyUnit = context.watch<EnergyUnitProvider>().energyUnit;

    switch (energyUnit) {
      case EnergyUnit.kcal:
        return kcal;
      case EnergyUnit.kJ:
        return UnitCalc.kcalToKj(kcal);
      case EnergyUnit.wh:
        return UnitCalc.kcalToWh(kcal);
    }
  }

  /// Returns the rounded display value.
  static int displayValue(BuildContext context, double kcal) {
    return convert(context, kcal).round();
  }

  /// Formats a stored kcal value without its unit suffix.
  static String formatValue(BuildContext context, double kcal) {
    return displayValue(context, kcal).toString();
  }

  /// Formats a stored kcal value as `"<value> <unit>"`.
  static String formatWithUnit(BuildContext context, double kcal) {
    return '${formatValue(context, kcal)} ${unitLabel(context)}';
  }

  /// Sums the rounded display values of individual rows.
  ///
  /// This keeps the total consistent with the values shown in the list.
  static String formatSumWithUnit(
    BuildContext context,
    Iterable<double> kcals,
  ) {
    final sum = kcals.fold<int>(
      0,
      (sum, kcal) => sum + displayValue(context, kcal),
    );

    return '$sum ${unitLabel(context)}';
  }
}
