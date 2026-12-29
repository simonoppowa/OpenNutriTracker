final _decimal = RegExp(r'^\d*[.,]?\d*$');

/// 1,660 or 1.660. As a decimal that is far below the smallest goal, so
/// the separator can only be grouping thousands.
final _groupedEnergy = RegExp(r'^\d{1,2}[.,]\d{3}$');

/// 1,000 or 1.000. Three decimals of a gram are no goal, so the separator
/// groups thousands.
final _groupedGrams = RegExp(r'^[1-9][.,]\d{3}$');

/// [text] typed as a daily calorie goal, in the unit shown and as a whole
/// number, or null when it is not clearly one number.
double? parseEnergyGoalInput(String text) => _parse(text, _groupedEnergy);

/// [text] typed as a macro goal in whole grams, which is what gram goals are
/// kept in, or null when it is not clearly one number.
double? parseGramGoalInput(String text) => _parse(text, _groupedGrams);

double? _parse(String text, RegExp groupedThousands) {
  if (groupedThousands.hasMatch(text)) {
    return double.parse(text.replaceAll(RegExp('[.,]'), ''));
  }
  if (!_decimal.hasMatch(text)) return null;
  return double.tryParse(text.replaceAll(',', '.'))?.roundToDouble();
}
