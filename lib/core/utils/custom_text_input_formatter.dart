import 'package:flutter/services.dart';

class CustomTextInputFormatter {
  /// Allows a decimal number with at most [maxDecimals] places (comma or
  /// period), normalising the separator to a period. Defaults to two decimals
  /// so every food-quantity field accepts the same precision; pass a different
  /// limit only where a field genuinely needs more.
  static List<TextInputFormatter> doubleOnly({int maxDecimals = 2}) =>
      <TextInputFormatter>[
        // Reject inputs with too many decimals by returning oldValue.
        // An anchored regex in `FilteringTextInputFormatter.allow` would
        // blank the entire field on the first invalid digit (e.g. "12.345"
        // → ""), which is jarring. A withFunction gives us fine-grained
        // control: only the offending keystroke is dropped.
        TextInputFormatter.withFunction((oldValue, newValue) {
          // A deletion always goes through. Fields are filled with stored
          // values that may not pass the checks below ("120-", "1e-7",
          // "3.3333333333333335"), and Backspace has to work on those too.
          if (_onlyRemoves(oldValue.text, newValue.text)) return newValue;

          final trimmed = _trimmed(newValue);
          final text = trimmed.text.replaceAll(',', '.');
          // Digits and one separator only: a minus or a second separator
          // from the number keyboard is dropped as typed. Let through,
          // "120-" parsed as no number: a nutrient was saved as an empty
          // value, the meal size as that raw text.
          if (!RegExp(r'^\d*\.?\d*$').hasMatch(text)) return oldValue;
          // A stored value may already have more decimals than the limit. It
          // can keep them, so that a digit deleted from "13.333333333333334"
          // can be typed again, but it gets no further ones.
          final decimals = _decimals(text);
          if (decimals > maxDecimals && decimals > _decimals(oldValue.text)) {
            return oldValue;
          }
          return trimmed;
        }),
        // Normalize comma → period separator (kept for convenience).
        TextInputFormatter.withFunction(
          (oldValue, newValue) =>
              newValue.copyWith(text: newValue.text.replaceAll(',', '.')),
        ),
      ];

  /// Like [doubleOnly], but shows a comma as the comma it was typed as, so
  /// the reader of the field has to take both. The number starts with a digit:
  /// a separator typed first is dropped, and none stays behind on its own.
  static List<TextInputFormatter> doubleAsTyped({int maxDecimals = 2}) {
    // The first formatter picks the keys, the second replaces the comma.
    final numberOnly = doubleOnly(maxDecimals: maxDecimals).first;
    final separatorFirst = RegExp(r'^[.,]');
    return [
      TextInputFormatter.withFunction((oldValue, newValue) {
        final value = numberOnly.formatEditUpdate(oldValue, newValue);
        if (!separatorFirst.hasMatch(value.text)) return value;
        if (_onlyRemoves(oldValue.text, value.text)) {
          return value.text.length == 1 ? TextEditingValue.empty : value;
        }
        // Left by deleting the digits before it: "2" makes "2.5" of ".5".
        return separatorFirst.hasMatch(oldValue.text) ? value : oldValue;
      }),
    ];
  }

  /// How many digits follow the first separator in [text].
  static int _decimals(String text) =>
      RegExp(r'[.,](\d*)').firstMatch(text)?.group(1)?.length ?? 0;

  /// Whether [next] is [old] with one part taken out and nothing added.
  static bool _onlyRemoves(String old, String next) {
    if (next.length >= old.length) return false;
    var same = 0;
    while (same < next.length && next[same] == old[same]) {
      same++;
    }
    return old.endsWith(next.substring(same));
  }

  /// [value] without the spaces or line break a pasted number often brings
  /// along, the cursor kept at the same character.
  static TextEditingValue _trimmed(TextEditingValue value) {
    final text = value.text.trim();
    if (text.length == value.text.length) return value;
    final leading = value.text.length - value.text.trimLeft().length;
    final offset = value.selection.extentOffset - leading;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset.clamp(0, text.length)),
    );
  }
}
