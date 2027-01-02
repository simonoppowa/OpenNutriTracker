import 'package:equatable/equatable.dart';

/// Which nutrients the person wants to see (#1312). Display only.
///
/// Two kinds. [energy], [carbs], [fat] and [protein] have always been on
/// screen: off hides them wherever the app asks. [highlights] are tracked
/// nutrients, as `NutrientPanelKeys`, that are also put at a glance: on Home,
/// on the Diary's day and at the top of a food's details. A nutrient that is
/// not among them keeps its usual places.
class ShownNutrients extends Equatable {
  static const energyKey = 'energy';
  static const carbsKey = 'carbs';
  static const fatKey = 'fat';
  static const proteinKey = 'protein';

  static const macroKeys = [energyKey, carbsKey, fatKey, proteinKey];

  final bool energy;
  final bool carbs;
  final bool fat;
  final bool protein;
  final Set<String> highlights;

  /// The default is what the app showed before there was a choice.
  const ShownNutrients({
    this.energy = true,
    this.carbs = true,
    this.fat = true,
    this.protein = true,
    this.highlights = const {},
  });

  /// What the one switch "Show calories and macros" stood for.
  const ShownNutrients.ofSwitch(bool on) : this(energy: on, carbs: on, fat: on);

  /// Reads `ConfigDBO.shownNutrients`. Null means that no choice was made
  /// yet: then the switch decides, so whoever had it off sees no more than
  /// before. Entries that are not text are skipped, which only ever hides.
  factory ShownNutrients.read(
    List<dynamic>? stored, {
    required bool showEnergyAndMacros,
  }) {
    if (stored == null) return ShownNutrients.ofSwitch(showEnergyAndMacros);
    final keys = stored.whereType<String>().toSet();
    return ShownNutrients(
      energy: keys.contains(energyKey),
      carbs: keys.contains(carbsKey),
      fat: keys.contains(fatKey),
      protein: keys.contains(proteinKey),
      highlights: keys.difference(macroKeys.toSet()),
    );
  }

  /// What [ShownNutrients.read] reads back, unknown highlights included.
  List<String> toKeys() => [
    if (energy) energyKey,
    if (carbs) carbsKey,
    if (fat) fatKey,
    if (protein) proteinKey,
    ...highlights,
  ];

  bool shows(String key) => switch (key) {
    energyKey => energy,
    carbsKey => carbs,
    fatKey => fat,
    proteinKey => protein,
    _ => highlights.contains(key),
  };

  ShownNutrients withKey(String key, {required bool shown}) =>
      ShownNutrients.read([
        for (final other in toKeys())
          if (other != key) other,
        if (shown) key,
      ], showEnergyAndMacros: false);

  bool get showsAnyMacro => carbs || fat || protein;

  /// Whether nothing is hidden that the old switch hid.
  bool get showsEnergyAndMacros => energy && carbs && fat;

  @override
  List<Object?> get props => [energy, carbs, fat, protein, highlights];
}
