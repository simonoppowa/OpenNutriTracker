import 'package:opennutritracker/generated/l10n.dart';

/// The nutrients a user can type in beyond energy, carbs, fat and protein,
/// in the order they are shown. The one list behind the custom food form's
/// Advanced fields and Quick Add's "More nutrients" (#818), so the two cannot
/// drift apart. They are also the ten the diary's nutrient panel sums.
enum ExtraNutrient {
  fiber('fiber', 'g'),
  saturatedFat('saturated-fat', 'g'),
  sugars('sugars', 'g'),
  sodium('sodium', 'mg'),
  calcium('calcium', 'mg'),
  iron('iron', 'mg'),
  potassium('potassium', 'mg'),
  magnesium('magnesium', 'mg'),
  vitaminD('vitamin-d', 'µg'),
  vitaminB12('vitamin-b12', 'µg');

  /// Its part of a kebab-case `Semantics` identifier.
  final String identifier;

  /// The unit the value is typed and stored in, whatever the unit settings.
  final String _unit;

  const ExtraNutrient(this.identifier, this._unit);

  /// The unit as shown. Only grams have a translation; mg and µg read the
  /// same in every language, as elsewhere in the app.
  String unit(S s) => _unit == 'g' ? s.gramUnit : _unit;

  String label(S s) => switch (this) {
    fiber => s.fiberLabel,
    saturatedFat => s.saturatedFatLabel,
    sugars => s.sugarLabel,
    sodium => s.sodiumLabel,
    calcium => s.calciumLabel,
    iron => s.ironLabel,
    potassium => s.potassiumLabel,
    magnesium => s.magnesiumLabel,
    vitaminD => s.vitaminDLabel,
    vitaminB12 => s.vitaminB12Label,
  };
}
