import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

/// Longest time one activity can be logged for here: a day. Above it the
/// number is a typo or another unit, not a workout.
const maxActivityMinutes = 1440;

/// Why a segment carries no usable time. The render site localizes it.
enum ActivityTimeIssue {
  /// No number at all.
  missing,

  /// Only a distance, "5 km". Never turned into a time: that needs a speed
  /// nobody stated.
  distance,

  /// A number, but not one that reads as a single time: "45" without a
  /// unit, a range, two times, "3 x 10 min".
  unclear,
}

/// One activity read from a typed description. [query] goes to
/// `matchActivity`; exactly one of [minutes] and [timeIssue] is set.
class ParsedActivityItem {
  /// The segment as typed, for the user to compare the row with.
  final String source;

  /// What is left of [source] without its times and distances. Empty when
  /// nothing but numbers was typed.
  final String query;

  /// Not checked against [maxActivityMinutes]: the row shows the number the
  /// user typed and says what is wrong with it.
  final double? minutes;
  final ActivityTimeIssue? timeIssue;

  /// True for `1:30`, which is read as hours and minutes but could have
  /// been meant as minutes and seconds.
  final bool readAsClock;

  const ParsedActivityItem({
    required this.source,
    required this.query,
    this.minutes,
    this.timeIssue,
    this.readAsClock = false,
  });

  @override
  String toString() =>
      'ParsedActivityItem(query: $query, minutes: $minutes, '
      'timeIssue: $timeIssue, readAsClock: $readAsClock)';
}

/// Distance symbols. They only pick the reason shown for a missing time, so
/// one that is absent costs a less exact message and nothing else.
const _distance = r'(?:km|k|mi|yd|км)(?:/\p{L}+)?(?!\p{L})|公里|千米|米';

const _number = r'\d+(?:[.,]\d+)*';
final _plainNumber = RegExp(r'^\d+(?:[.,]\d{1,2})?$');
final _unspaced = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]',
  unicode: true,
);
final _anyDigit = RegExp(r'\p{N}', unicode: true);
final _wordCharacter = RegExp(r'[\p{L}\p{M}\p{N}]', unicode: true);

/// Reads "45 min easy run, then 20 min yoga" into one item per activity.
///
/// Splits like [parseMealText] and, like it, knows symbols rather than
/// words (#600): `min` and `h`, `1:30`, `1h30`, either decimal separator.
/// [minuteLabels] and [hourLabels] are the unit names the app already shows
/// in the user's language; a typed word also counts when it is the first
/// three or more letters of one, so "Stunde" is read through "Stunden".
///
/// Unlike an amount in a meal, the time may stand anywhere in its segment,
/// because "then 20 min yoga" is how a second activity is written. Words
/// that are neither time nor activity stay in the query.
List<ParsedActivityItem> parseActivityText(
  String input, {
  Iterable<String> minuteLabels = const [],
  Iterable<String> hourLabels = const [],
}) {
  final minute = _unitPattern(['min', ...minuteLabels]);
  final hour = _unitPattern(['h', ...hourLabels]);
  // Not preceded by a digit, separator or dash, so half of ".5 h", "-5 min"
  // or "30-45 min" is never read as the whole time.
  final token = RegExp(
    r'(?<![\p{N}.,:\-−–])(?:'
    r'(?<clockH>\d{1,3}):(?<clockM>\d{2})(?::(?<clockS>\d{2}))?(?![\d:]|[.,]\d)'
    '(?:\\s*(?:(?<clockHUnit>$hour)|(?<clockMUnit>$minute)))?'
    '|(?<bothH>\\d+)\\s*(?:$hour)'
    '(?:\\s*(?<bothM>\\d+)\\s*(?:$minute)'
    '|(?<gluedM>\\d{1,2}(?=[mм])|\\d{2})[mм]?(?![\\p{L}\\d:]|[.,]\\d))'
    '|(?<hours>$_number)\\s*(?:$hour)'
    '|(?<minutes>$_number)\\s*(?:$minute)'
    '|(?<metres>$_number)\\s*[mм](?:/\\p{L}+)?(?!\\p{L})'
    '|(?<distance>$_number)\\s*(?:$_distance)'
    ')',
    caseSensitive: false,
    unicode: true,
  );
  return [
    for (final segment in splitTypedList(input)) _parseSegment(segment, token),
  ];
}

ParsedActivityItem _parseSegment(String segment, RegExp token) {
  final times = <double?>[];
  var hasDistance = false;
  var hasMetres = false;
  var hasHoursOnly = false;
  var readAsClock = false;

  for (final match in token.allMatches(segment)) {
    String? group(String name) => match.namedGroup(name);
    if (group('distance') != null) {
      hasDistance = true;
    } else if (group('metres') != null) {
      hasDistance = hasMetres = true;
    } else if (group('clockH') != null) {
      final minutes = int.parse(group('clockM')!);
      final seconds = int.parse(group('clockS') ?? '0');
      final isBare = group('clockHUnit') == null && group('clockS') == null;
      // "1:30 min" contradicts hours and minutes. "18:30" and "45:00" are a
      // time of day or minutes and seconds, unless an "h" says otherwise.
      final valid =
          minutes < 60 &&
          seconds < 60 &&
          group('clockMUnit') == null &&
          !(isBare && group('clockH')!.length > 1);
      times.add(
        valid
            ? int.parse(group('clockH')!) * 60 + minutes + seconds / 60
            : null,
      );
      readAsClock = isBare;
    } else if (group('bothH') != null) {
      final hours = double.parse(group('bothH')!);
      final minutes = double.parse((group('bothM') ?? group('gluedM'))!);
      times.add(minutes < 60 ? hours * 60 + minutes : null);
    } else if (group('hours') != null) {
      final hours = _parseNumber(group('hours')!);
      times.add(hours == null ? null : hours * 60);
      hasHoursOnly = true;
    } else {
      times.add(_parseNumber(group('minutes')!));
    }
  }

  final rest = segment.replaceAll(token, ' ');
  final wordCharacters = _wordCharacter.allMatches(rest);
  final query = wordCharacters.isEmpty
      ? ''
      : rest
            .substring(wordCharacters.first.start, wordCharacters.last.end)
            .replaceAll(RegExp(r'\s+'), ' ');

  // A number left over may multiply the time ("3 x 10 min") or belong to
  // nothing we know; either way the time is not certain. Nor is it for
  // "1 h 5 m", where the "m" can be minutes or metres.
  final ActivityTimeIssue? issue;
  if (_anyDigit.hasMatch(rest) ||
      times.length > 1 ||
      (hasHoursOnly && hasMetres)) {
    issue = ActivityTimeIssue.unclear;
  } else if (times.isEmpty) {
    issue = hasDistance
        ? ActivityTimeIssue.distance
        : ActivityTimeIssue.missing;
  } else {
    final minutes = times.single;
    // The upper bound only keeps the number printable.
    issue = minutes == null || minutes > 99999
        ? ActivityTimeIssue.unclear
        : null;
  }

  return ParsedActivityItem(
    source: segment,
    query: query,
    minutes: issue == null ? times.single : null,
    timeIssue: issue,
    readAsClock: issue == null && readAsClock,
  );
}

/// Null for more than two decimals: "1,000 min" is a thousand to some
/// readers and one to others.
double? _parseNumber(String raw) =>
    _plainNumber.hasMatch(raw) ? double.parse(raw.replaceAll(',', '.')) : null;

/// An alternation of [labels] and their beginnings, longest first. A label
/// in a script without spaces needs no word end: `45分钟瑜伽`.
String _unitPattern(List<String> labels) {
  final spaced = <String>{};
  final unspaced = <String>{};
  for (final label in labels.map((l) => l.trim())) {
    if (label.isEmpty) continue;
    if (_unspaced.hasMatch(label)) {
      unspaced.add(label);
      continue;
    }
    spaced.add(label);
    for (var end = 3; end < label.length; end++) {
      spaced.add(label.substring(0, end));
    }
  }
  String join(Set<String> forms) =>
      (forms.toList()..sort((a, b) => b.length - a.length))
          .map(RegExp.escape)
          .join('|');
  return [
    if (unspaced.isNotEmpty) join(unspaced),
    '(?:${join(spaced)})(?!\\p{L})',
  ].join('|');
}
