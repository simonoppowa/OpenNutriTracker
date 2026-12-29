import 'dart:math';

import 'package:intl/intl.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// An ingredient's amount as the recipe screens show it: "2 servings" is
/// "2 порции" for a Russian user, 0.25 kg is "0,25 kg" for a German one.
String ingredientAmountText(S s, double amount, String unit) {
  final decimals = _decimals(amount, unit);
  // The plural goes with the number on screen, not with what was rounded off.
  final shown = double.parse(amount.toStringAsFixed(decimals));
  final number = NumberFormat('0', s.localeName)
    ..maximumFractionDigits = decimals;
  final unitText = unit == 'serving'
      ? s.measureUnitServing(shown)
      : ingredientUnitLabel(s, unit);
  return '${number.format(shown)} $unitText';
}

/// The name of a stored ingredient [unit] on its own, as in the unit menu.
/// Imported recipes can carry any unit; one without a text stays as it is.
String ingredientUnitLabel(S s, String unit) => switch (unit) {
  'serving' => s.servingLabel,
  'g' => s.gramUnit,
  'kg' => s.kgLabel,
  'oz' => s.ozUnit,
  'ml' => s.milliliterUnit,
  'l' => s.literUnit,
  'fl.oz' || 'fl oz' => s.flOzUnit,
  'gml' || 'g/ml' => s.gramMilliliterUnit,
  _ => unit,
};

/// Two decimals like every food amount, and three for kilograms and litres,
/// where the third is a whole gram or millilitre. A smaller amount gets as
/// many as its first three digits need, so that it never reads as nothing.
int _decimals(double amount, String unit) {
  final size = amount.abs();
  if (size > 0 && size < 0.1) {
    return min((-log(size) / ln10).ceil() + 2, 20);
  }
  return unit == 'kg' || unit == 'l' ? 3 : 2;
}
