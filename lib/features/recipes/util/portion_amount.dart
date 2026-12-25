/// [value] with at most two decimals and no trailing zeros, the precision
/// the app's amount fields accept: 3, 0.5, 0.33.
String formatPortionAmount(double value) {
  final text = value.toStringAsFixed(2);
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// The amount typed as [text], or null unless it is a number above zero.
double? parsePortionAmount(String text) {
  final value = double.tryParse(text.trim().replaceAll(',', '.'));
  return value != null && value.isFinite && value > 0 ? value : null;
}
