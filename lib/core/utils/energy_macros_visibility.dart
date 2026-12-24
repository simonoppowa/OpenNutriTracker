import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

/// Whether calories, carbs and fat are shown (#1312).
///
/// Display only: nothing stored, calculated or exported depends on it. Seeded
/// from the saved config at app start and updated from Settings, like
/// `EnergyUnitProvider`, so every widget that reads it rebuilds at once.
class EnergyMacrosVisibilityProvider extends ChangeNotifier {
  bool _shown;

  EnergyMacrosVisibilityProvider({required bool shown}) : _shown = shown;

  bool get shown => _shown;

  void update(bool shown) {
    if (_shown == shown) return;
    _shown = shown;
    notifyListeners();
  }
}

/// The one rule every screen asks before it shows a figure for energy, carbs
/// or fat, or anything that gives one away: a colour, an order, a streak.
/// Protein, fibre, water and the other nutrients do not depend on it.
///
/// Call it from a build method. A new place that shows such a figure has to
/// ask it too. Not asked by the forms the user fills in or by the goal
/// settings, which would be unusable without the figures; the description of
/// the setting says so.
///
/// Shown without a provider, which only happens in tests that pump a widget
/// on its own: `main.dart` always supplies one, and has to be told the value.
bool showsEnergyAndMacros(BuildContext context) =>
    context.watch<EnergyMacrosVisibilityProvider?>()?.shown ?? true;
