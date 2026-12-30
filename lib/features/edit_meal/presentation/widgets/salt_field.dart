import 'package:flutter/material.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

/// Salt in grams, for food labels that state salt instead of sodium (#846).
///
/// Only sodium is stored and saved: this field is a second view of
/// [sodiumController], which holds milligrams. Typing here fills the sodium
/// field, and any change of the sodium text shows here. Neither conversion
/// writes to the field it came from, so the text being typed is never
/// reformatted, and a food that is opened and saved keeps its sodium exactly.
class SaltField extends StatefulWidget {
  final TextEditingController sodiumController;
  final InputDecoration decoration;

  const SaltField({
    super.key,
    required this.sodiumController,
    required this.decoration,
  });

  @override
  State<SaltField> createState() => _SaltFieldState();
}

class _SaltFieldState extends State<SaltField> {
  /// 1 mg of salt, finer than any label states it.
  static const _saltDecimals = 3;

  /// What the sodium field accepts: the [CustomTextInputFormatter.doubleOnly]
  /// default.
  static const _sodiumDecimals = 2;

  final _saltController = TextEditingController();

  /// The sodium text this field last read or wrote. The controller also
  /// notifies for cursor moves, and for this field's own writes.
  String? _knownSodium;

  /// The last salt shown for a sodium text, and that text. Salt is rounded,
  /// so typing the shown amount back restores the sodium it stood for. Null
  /// for 0, which means none when it is typed, not a trace that rounds to it.
  ({String salt, String sodium})? _shown;

  @override
  void initState() {
    super.initState();
    _showSodium();
    widget.sodiumController.addListener(_showSodium);
  }

  @override
  void dispose() {
    widget.sodiumController.removeListener(_showSodium);
    _saltController.dispose();
    super.dispose();
  }

  void _showSodium() {
    final sodiumText = widget.sodiumController.text;
    if (sodiumText == _knownSodium) return;
    _knownSodium = sodiumText;

    if (sodiumText.trim().isEmpty) {
      _saltController.clear();
      return;
    }
    final sodiumMg = _amount(sodiumText);
    // Not a number yet (a lone "."): wait for the next keystroke.
    if (sodiumMg == null) return;
    final saltText = _format(UnitCalc.sodiumMgToSaltG(sodiumMg), _saltDecimals);
    _shown = saltText == '0' ? null : (salt: saltText, sodium: sodiumText);
    _saltController.text = saltText;
  }

  void _onSaltTyped(String saltText) {
    final String sodiumText;
    if (saltText.trim().isEmpty) {
      sodiumText = '';
    } else if (saltText == _shown?.salt) {
      sodiumText = _shown!.sodium;
    } else {
      final saltG = _amount(saltText);
      if (saltG == null) return;
      sodiumText = _format(UnitCalc.saltGToSodiumMg(saltG), _sodiumDecimals);
    }
    _knownSodium = sodiumText;
    widget.sodiumController.text = sodiumText;
  }

  static double? _amount(String text) {
    final value = text.toDoubleOrNull();
    return value == null || value < 0 ? null : value;
  }

  /// Zeros that end a decimal part. Not those of a whole number, nor of the
  /// exponent Dart writes from 1e21 on.
  static final _trailingZeros = RegExp(r'\.0+$|(?<=\.\d+)0+$');

  /// [value] with at most [decimals] places and no trailing zeros.
  static String _format(double value, int decimals) =>
      value.toStringAsFixed(decimals).replaceFirst(_trailingZeros, '');

  @override
  Widget build(BuildContext context) {
    return Semantics(
      identifier: 'edit-meal-salt-input',
      child: TextFormField(
        controller: _saltController,
        onChanged: _onSaltTyped,
        inputFormatters: CustomTextInputFormatter.doubleOnly(
          maxDecimals: _saltDecimals,
        ),
        decoration: widget.decoration,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
    );
  }
}
