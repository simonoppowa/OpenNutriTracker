import 'package:flutter/widgets.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The published equation the daily energy expenditure (TDEE) is estimated
/// with (#1311). Chosen per profile under Settings → Goals & nutrition.
enum EnergyEquationEntity {
  /// IOM 2005, p. 204. The default: what every build used before the
  /// setting existed, and what a profile that never chose keeps.
  iom2005('iom2005'),

  /// Mifflin-St Jeor 1990 resting energy times an EFSA 2013 activity level.
  mifflinStJeor('mifflinStJeor');

  /// The value stored in the config and written to backups. Kept apart from
  /// the enum name so a rename cannot change what is stored.
  final String key;

  const EnergyEquationEntity(this.key);

  static const defaultEquation = iom2005;

  // Citations stay in English, as on the Sources screen.
  static const citationIom2005 =
      'Institute of Medicine (2005). Dietary Reference Intakes for '
      'Energy, Carbohydrate, Fiber, Fat, Fatty Acids, Cholesterol, '
      'Protein, and Amino Acids. National Academies Press.';
  static const citationMifflin1990 =
      'Mifflin MD, et al. (1990). A new predictive equation for resting '
      'energy expenditure in healthy individuals. American Journal of '
      'Clinical Nutrition, 51(2):241–247.';
  static const citationEfsa2013 =
      'EFSA NDA Panel (2013). Scientific Opinion on Dietary Reference '
      'Values for energy. EFSA Journal, 11(1):3005.';

  /// The sources of the equation and of the activity values it uses.
  List<String> get citations => switch (this) {
    EnergyEquationEntity.iom2005 => const [citationIom2005],
    EnergyEquationEntity.mifflinStJeor => const [
      citationMifflin1990,
      citationEfsa2013,
    ],
  };

  /// Locale-independent suffix for `Semantics(identifier:)`.
  String get identifier => switch (this) {
    EnergyEquationEntity.iom2005 => 'iom-2005',
    EnergyEquationEntity.mifflinStJeor => 'mifflin-st-jeor',
  };

  /// The equation stored as [key], or null when there is none by that name.
  static EnergyEquationEntity? fromKey(String? key) {
    for (final equation in values) {
      if (equation.key == key) return equation;
    }
    return null;
  }

  String getDescription(BuildContext context) => switch (this) {
    EnergyEquationEntity.iom2005 => S.of(context).energyEquationIomDescription,
    EnergyEquationEntity.mifflinStJeor =>
      S.of(context).energyEquationMifflinDescription,
  };

  /// The name for the UI. IOM 2005 carries the "(recommended)" mark the app
  /// showed next to it before there was a choice.
  String getName(BuildContext context) {
    final s = S.of(context);
    switch (this) {
      case EnergyEquationEntity.iom2005:
        return '${s.calculationsTDEEIOM2006Label} '
            '${s.calculationsRecommendedLabel}';
      case EnergyEquationEntity.mifflinStJeor:
        return s.calculationsTDEEMifflinLabel;
    }
  }
}
