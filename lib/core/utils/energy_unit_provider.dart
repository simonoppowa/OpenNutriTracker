import 'package:flutter/foundation.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';

/// Tracks the unit the user wants energy values shown in: kilocalories,
/// kilojoules or watt-hours. Storage is always in kcal — this preference
/// only affects rendering.
///
/// Mirrors [LocaleProvider] / [ThemeModeProvider]: seeded from the
/// persisted config at app start and updated from Settings when the
/// user picks a different unit, so widgets that listen to it rebuild
/// without having to thread the unit through every Bloc state.
class EnergyUnitProvider extends ChangeNotifier {
  EnergyUnit energyUnit;

  /// [usesKilojoules] is a shorthand for kJ, or kcal when false. There is no
  /// getter for it: code that asked only "kJ or not" would read Wh as kcal.
  EnergyUnitProvider({
    EnergyUnit energyUnit = EnergyUnit.kcal,
    bool? usesKilojoules,
  }) : energyUnit = switch (usesKilojoules) {
         null => energyUnit,
         true => EnergyUnit.kJ,
         false => EnergyUnit.kcal,
       };

  void updateEnergyUnit(EnergyUnit energyUnit) {
    if (this.energyUnit == energyUnit) return;
    this.energyUnit = energyUnit;
    notifyListeners();
  }
}
