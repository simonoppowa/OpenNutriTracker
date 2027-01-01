import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The unit energy is shown and typed in (#177, #1716). Stored energy is
/// always kcal. Persisted as the enum index, so the declaration order must
/// stay stable.
enum EnergyUnit {
  kcal,
  kJ,
  wh;

  /// The stored choice. A config from before there were three units has no
  /// [index], only the older kJ switch.
  static EnergyUnit fromStored(int? index, {required bool? usesKilojoules}) {
    if (index != null && index >= 0 && index < values.length) {
      return values[index];
    }
    return usesKilojoules == true ? kJ : kcal;
  }

  double fromKcal(double kcal) => switch (this) {
    EnergyUnit.kcal => kcal,
    EnergyUnit.kJ => UnitCalc.kcalToKj(kcal),
    EnergyUnit.wh => UnitCalc.kcalToWh(kcal),
  };

  double toKcal(double value) => switch (this) {
    EnergyUnit.kcal => value,
    EnergyUnit.kJ => UnitCalc.kjToKcal(value),
    EnergyUnit.wh => UnitCalc.whToKcal(value),
  };

  /// The short label behind a number: "kcal", "kJ" or "Wh".
  String label(S s) => switch (this) {
    EnergyUnit.kcal => s.kcalLabel,
    EnergyUnit.kJ => s.kjLabel,
    EnergyUnit.wh => s.whLabel,
  };
}
