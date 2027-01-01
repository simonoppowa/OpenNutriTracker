/// The name of an extra meal: one the user added in Settings next to
/// breakfast, lunch, dinner and snack (#1562).
///
/// The name is the meal's identity. Each entry stores it, so an entry keeps
/// its meal when the meal is taken off the list in Settings, when a backup is
/// restored on a device without that list, and when it is copied to another
/// profile. Names that differ only in case or spacing are the same meal.
class ExtraMealName {
  const ExtraMealName._();

  /// The longest name the Settings dialog accepts.
  static const maxLength = 40;

  static final _whitespace = RegExp(r'\s+');

  /// [raw] with runs of whitespace, line breaks included, made one space and
  /// the ends trimmed. Null when nothing is left, which means no extra meal.
  static String? clean(String? raw) {
    final name = raw?.replaceAll(_whitespace, ' ').trim() ?? '';
    return name.isEmpty ? null : name;
  }

  /// What two spellings of one meal have in common.
  static String keyOf(String name) => (clean(name) ?? '').toLowerCase();

  /// [names] cleaned, without the blank ones and without a name that repeats
  /// an earlier one.
  static List<String> cleanAll(Iterable<String> names) {
    final seen = <String>{};
    return [
      for (final name in names)
        if (clean(name) case final cleaned? when seen.add(keyOf(cleaned)))
          cleaned,
    ];
  }
}
