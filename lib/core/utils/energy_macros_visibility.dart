import 'package:flutter/widgets.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:provider/provider.dart';

/// Which nutrients are shown (#1312).
///
/// Display only: nothing stored, calculated or exported depends on it. Seeded
/// from the saved config at app start and updated from Settings, like
/// `EnergyUnitProvider`, so every widget that reads it rebuilds at once.
class EnergyMacrosVisibilityProvider extends ChangeNotifier {
  ShownNutrients _nutrients;

  EnergyMacrosVisibilityProvider.of(this._nutrients);

  /// Everything as usual, or calories, carbs and fat hidden.
  EnergyMacrosVisibilityProvider({required bool shown})
    : this.of(ShownNutrients.ofSwitch(shown));

  ShownNutrients get nutrients => _nutrients;

  void update(ShownNutrients nutrients) {
    if (_nutrients == nutrients) return;
    _nutrients = nutrients;
    notifyListeners();
  }
}

/// The one rule every screen asks before it shows a figure for energy, carbs,
/// fat or protein, or anything that gives one away: a colour, an order, a
/// streak. Fibre, water and the other nutrients keep their usual places
/// whatever is chosen; [ShownNutrients.highlights] only adds some of them on
/// Home, on the Diary's day and at the top of a food's details.
///
/// Call it from a build method. A new place that shows such a figure has to
/// ask it too. Not asked by the forms the user fills in or by the goal
/// settings, which would be unusable without the figures; the description of
/// the setting says so.
///
/// The defaults without a provider, which only happens in tests that pump a
/// widget on its own: `main.dart` always supplies one, and has to be told the
/// value.
ShownNutrients shownNutrients(BuildContext context) =>
    context.watch<EnergyMacrosVisibilityProvider?>()?.nutrients ??
    const ShownNutrients();

/// For something that cannot be split into single nutrients: shown only while
/// energy, carbs and fat all are. Ask [shownNutrients] where it can be.
bool showsEnergyAndMacros(BuildContext context) =>
    shownNutrients(context).showsEnergyAndMacros;
