import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The field a body fat percentage is typed into, for a reading and for the
/// target alike (#1287), so both take the same input and the same limits.
class BodyFatPercentField extends StatelessWidget {
  /// Up to three digits and one decimal, with either decimal mark.
  static final _input = RegExp(r'^\d{0,3}([.,]\d?)?$');

  final String identifier;
  final TextEditingController controller;
  final bool showError;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;

  const BodyFatPercentField({
    super.key,
    required this.identifier,
    required this.controller,
    required this.showError,
    required this.onChanged,
    required this.onSubmitted,
  });

  /// [percent] as the field shows it, selected so that typing replaces it.
  static TextEditingValue prefilled(double percent, String localeTag) {
    final text = formatBodyFatNumber(percent, localeTag);
    return TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
  }

  /// The percentage in [text], or null when it is none the log accepts.
  static double? parse(String text) {
    final percent = text.toLenientDoubleOrNull();
    return percent != null && Ranges.isValidBodyFatPercent(percent)
        ? percent
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Semantics(
      identifier: identifier,
      child: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          // Refuses the keystroke that does not fit.
          // `FilteringTextInputFormatter` would empty the field.
          TextInputFormatter.withFunction(
            (oldValue, newValue) =>
                _input.hasMatch(newValue.text) ? newValue : oldValue,
          ),
        ],
        decoration: InputDecoration(
          labelText: s.bodyFatLabel,
          suffixText: '%',
          errorMaxLines: 3,
          errorText: showError
              ? s.bodyFatRangeError(
                  Ranges.minBodyFatPercent.toInt(),
                  Ranges.maxBodyFatPercent.toInt(),
                )
              : null,
        ),
        onChanged: (_) => onChanged(),
        onSubmitted: (_) => onSubmitted(),
      ),
    );
  }
}
