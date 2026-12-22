import 'package:flutter/foundation.dart';
import 'energy_unit.dart';

/// Tracks the user's preferred energy display unit.
/// Stored energy values remain in kcal; this preference only affects rendering.
class EnergyUnitProvider extends ChangeNotifier {
  EnergyUnit energyUnit;

  EnergyUnitProvider({
    EnergyUnit energyUnit = EnergyUnit.kcal,
    bool? usesKilojoules,
  }) : energyUnit = usesKilojoules == null
           ? energyUnit
           : (usesKilojoules ? EnergyUnit.kJ : EnergyUnit.kcal);

  void updateEnergyUnit(EnergyUnit energyUnit) {
    if (this.energyUnit == energyUnit) return;

    this.energyUnit = energyUnit;
    notifyListeners();
  }

  // Legacy compatibility while existing consumers are migrated.
  bool get usesKilojoules => energyUnit == EnergyUnit.kJ;

  void updateUsesKilojoules(bool usesKilojoules) {
    updateEnergyUnit(usesKilojoules ? EnergyUnit.kJ : EnergyUnit.kcal);
  }
}
