import 'dart:convert';

/// Checks for values that Dart reads without complaint but no file can mean.
abstract final class StrictImportValues {
  /// [jsonDecode], but a number too large for a double (`1e400`), which
  /// decodes to an infinity, is a [FormatException]: stored on the device it
  /// would make the next JSON export throw. So is an impossible date under
  /// one of [dateKeys]; text that is no date at all is left to the caller.
  static Object? decodeJson(String source, {Set<String> dateKeys = const {}}) =>
      jsonDecode(
        source,
        reviver: (key, value) {
          if (value is double && !value.isFinite) {
            throw FormatException('Not a finite number', '$key');
          }
          if (value is String &&
              dateKeys.contains(key) &&
              DateTime.tryParse(value) != null &&
              tryParseDate(value) == null) {
            throw FormatException('Not an existing date', value);
          }
          return value;
        },
      );

  // The parts of the text `DateTime.parse` reads, except the fraction of a
  // second, which cannot be out of range.
  static final _dateParts = RegExp(
    r'^([+-]?\d{4,6})-?(\d\d)-?(\d\d)'
    r'(?:[ T](\d\d)(?::?(\d\d)(?::?(\d\d)(?:[.,]\d+)?)?)?'
    r'(?: ?[zZ]| ?[+-](\d\d)(?::?(\d\d))?)?)?$',
  );

  /// [DateTime.tryParse], but null for a date or time that does not exist.
  /// `DateTime` counts those on: 2026-02-30 becomes 2 March.
  ///
  /// Only the text is checked, not the local time it turns into. That one can
  /// differ for a real date: where the clocks go forward at midnight, the day
  /// starts at 01:00.
  static DateTime? tryParseDate(String text) {
    final parsed = DateTime.tryParse(text);
    final parts = _dateParts.firstMatch(text);
    if (parsed == null || parts == null) return null;
    int part(int group) => int.parse(parts.group(group) ?? '0');

    final day = DateTime.utc(part(1), part(2), part(3));
    if (day.year != part(1) || day.month != part(2) || day.day != part(3)) {
      return null;
    }
    final (hour, minute, second) = (part(4), part(5), part(6));
    // ISO 8601 writes the end of a day as 24:00.
    final isEndOfDay = hour == 24 && minute == 0 && second == 0;
    if (hour > 23 && !isEndOfDay || minute > 59 || second > 59) return null;
    if (part(7) > 23 || part(8) > 59) return null;
    return parsed;
  }
}
