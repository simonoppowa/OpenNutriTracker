import 'package:flutter/services.dart';

/// Lets a field hold one number: digits with `.` or `,`.
///
/// Pasted text may carry one of [units] behind the number, which is dropped.
/// Any other edit is refused and the field keeps what it had. Stripping the
/// characters that don't belong instead joins what they separate, so a range
/// such as "20-30 g" became 2030.
class NumberWithUnitFormatter extends TextInputFormatter {
  final Set<String> _units;

  NumberWithUnitFormatter(Iterable<String> units)
    : _units = {for (final unit in units) unit.toLowerCase()};

  static final _number = RegExp(r'^[0-9.,]+');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) return newValue;
    final text = newValue.text.trim();
    final number = _number.stringMatch(text);
    if (number == null) return oldValue;
    if (number == newValue.text) return newValue;
    final rest = text.substring(number.length).trim().toLowerCase();
    if (rest.isNotEmpty && !_units.contains(rest)) return oldValue;
    return TextEditingValue(
      text: number,
      selection: TextSelection.collapsed(offset: number.length),
    );
  }
}
