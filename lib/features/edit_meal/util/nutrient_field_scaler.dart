import 'package:flutter/widgets.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

/// Shows nutrient fields for another amount of food, such as one serving
/// instead of 100 g, without the rounding of what is shown reaching the
/// stored food: a field the user leaves alone keeps its exact value.
class NutrientFieldScaler {
  final _exact = <TextEditingController, ({String text, double? value})>{};

  /// Multiplies the number in each of [fields] by [factor]. A blank field, or
  /// one that holds no number, stays as it is.
  void scale(Iterable<TextEditingController> fields, double factor) {
    if (factor == 1 || !factor.isFinite || factor <= 0) return;
    for (final field in fields) {
      final current = textOf(field).toDoubleOrNull();
      if (current == null) continue;
      // 12 digits drop the noise of binary fractions (0.1 * 3) and no more.
      final value = double.parse((current * factor).toStringAsPrecision(12));
      field.text = _shown(value);
      hold(field, value);
    }
  }

  /// Keeps [value] as the exact number behind the text [field] shows now.
  /// Null when that text stands for no number.
  void hold(TextEditingController field, double? value) =>
      _exact[field] = (text: field.text, value: value);

  /// Whether the user changed [field] since [hold], or since it was blank.
  bool isEdited(TextEditingController field) =>
      field.text != (_exact[field]?.text ?? '');

  /// The number last held for [field].
  double? exactOf(TextEditingController field) => _exact[field]?.value;

  /// The number in [field] as text to save: the exact one while the field
  /// still shows what stands for it, else what the user typed.
  String textOf(TextEditingController field) =>
      (isEdited(field) ? null : exactOf(field)?.toString()) ?? field.text;

  /// Two decimals, the most the fields accept, except where that would show a
  /// small amount (a vitamin in µg) as nothing.
  static String _shown(double value) => double.parse(
    value.abs() < 0.1 ? value.toStringAsPrecision(2) : value.toStringAsFixed(2),
  ).toString();
}
