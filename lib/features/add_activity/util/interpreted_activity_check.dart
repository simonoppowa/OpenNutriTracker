import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/features/add_activity/domain/activity_tool.dart';
import 'package:opennutritracker/features/add_activity/util/activity_text_parser.dart';

/// A stretch of the sent text.
typedef QuoteSpan = ({int start, int end});

/// An activity a model found, after it was compared with what the user typed.
class CheckedActivity {
  /// Where [source] stands in the sent text.
  final QuoteSpan span;

  /// The user's own words, not the model's copy of them.
  final String source;

  /// Null when the model named none, or one the app does not have.
  final PhysicalActivityEntity? activity;

  /// Exactly one of [minutes] and [timeIssue] is set.
  final double? minutes;
  final ActivityTimeIssue? timeIssue;
  final bool readAsClock;

  /// True when the time rests on the model: "half an hour" is no time the app
  /// reads by itself, and "20 min each" stands beside this activity's words.
  final bool isTimeFromAi;

  /// Distance and intensity as typed. They change no calories.
  final String? stated;

  const CheckedActivity({
    required this.span,
    required this.source,
    required this.activity,
    required this.minutes,
    required this.timeIssue,
    required this.readAsClock,
    required this.isTimeFromAi,
    required this.stated,
  });
}

/// Compares what a model answered with the [input] it was given (#1757).
///
/// The model has to quote, and only quotes that stand in [input] count:
///
/// - An entry whose words the user did not type is dropped.
/// - A time needs the user's words for it, and they must not be the distance.
///   Where the app can read the time of the entry itself, its own reading is
///   used. A part of a time it cannot read, "10 min" of "3 x 10 min", is not.
/// - An activity that is named twice for the same words counts once.
/// - A code that is not one of [activities] leaves the activity open.
///
/// So a reply that ignores the prompt, or a text that tries to instruct the
/// model, can at worst pick a wrong activity from the list or a wrong time
/// for words the user typed. Both are on the review screen.
List<CheckedActivity> checkInterpretedActivities(
  List<InterpretedActivity> items, {
  required String input,
  required List<PhysicalActivityEntity> activities,
  Iterable<String> minuteLabels = const [],
  Iterable<String> hourLabels = const [],
}) {
  final byCode = {for (final activity in activities) activity.code: activity};
  final text = _QuotedText(input);

  /// The app's own reading. Words from several rows have several parts.
  List<ParsedActivityItem> parse(QuoteSpan span) => parseActivityText(
    input.substring(span.start, span.end),
    minuteLabels: minuteLabels,
    hourLabels: hourLabels,
  );

  /// The one time in [parts], or null when they hold none or an unclear one.
  ParsedActivityItem? timeIn(List<ParsedActivityItem> parts) {
    final timed = [
      for (final part in parts)
        if (part.minutes != null) part,
    ];
    return timed.length == 1 &&
            !parts.any((p) => p.timeIssue == ActivityTimeIssue.unclear)
        ? timed.single
        : null;
  }

  final checked = <CheckedActivity>[];
  var searchFrom = 0;
  for (final item in items) {
    // Onwards from the last entry first: "run 10 min, yoga, run 10 min".
    final span = text.find(item.text, from: searchFrom) ?? text.find(item.text);
    if (span == null) continue;
    searchFrom = span.end;
    final activity = byCode[item.code];
    if (activity != null &&
        checked.any((c) => c.activity == activity && _overlap(c.span, span))) {
      continue;
    }

    final distance = text.findNear(item.distance, span);
    final intensity = text.findNear(item.intensity, span);
    var duration = text.findNear(item.durationText, span);
    if (duration != null && distance != null && _overlap(duration, distance)) {
      duration = null;
    }

    final parts = parse(span);
    final quoted = duration == null
        ? const <ParsedActivityItem>[]
        : parse(duration);
    final isDistance = quoted.any(
      (part) => part.timeIssue == ActivityTimeIssue.distance,
    );
    final inEntry = timeIn(parts);
    final isBeside =
        duration != null &&
        (duration.start < span.start || duration.end > span.end);
    final own = inEntry ?? (isBeside ? timeIn(quoted) : null);
    final fromAi = own?.minutes == null && duration != null && !isDistance
        ? _usable(item.minutes)
        : null;
    final minutes = own?.minutes ?? fromAi;

    checked.add(
      CheckedActivity(
        span: span,
        source: input.substring(span.start, span.end),
        activity: activity,
        minutes: minutes,
        timeIssue: minutes != null
            ? null
            : distance != null || isDistance
            ? ActivityTimeIssue.distance
            : duration != null
            ? ActivityTimeIssue.unclear
            : parts.length == 1
            ? parts.single.timeIssue
            : parts.any(
                (p) =>
                    p.minutes != null ||
                    p.timeIssue == ActivityTimeIssue.unclear,
              )
            ? ActivityTimeIssue.unclear
            : ActivityTimeIssue.missing,
        readAsClock: own?.readAsClock ?? false,
        isTimeFromAi: fromAi != null || own != null && inEntry == null,
        stated: distance == null && intensity == null
            ? null
            : [
                for (final span in [distance, intensity])
                  if (span != null) input.substring(span.start, span.end),
              ].join(', '),
      ),
    );
  }
  return checked;
}

bool _overlap(QuoteSpan a, QuoteSpan b) => a.start < b.end && b.start < a.end;

/// Null for what cannot be a time. One above a day is kept, so that the row
/// can show it and say what is wrong. The bound keeps it printable.
double? _usable(double? minutes) =>
    minutes == null || minutes <= 0 || minutes > 99999 ? null : minutes;

final _wordCharacter = RegExp(r'[\p{L}\p{M}\p{N}]', unicode: true);

/// Scripts that put no space between words, or add endings to them, so that
/// a quote may well start or end next to another letter.
const _joinedScripts =
    r'\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}'
    r'\p{Script=Hangul}\p{Script=Thai}\p{Script=Lao}\p{Script=Khmer}'
    r'\p{Script=Myanmar}';

/// Finds quotes by their letters and digits alone, so that a model changing
/// spaces, capitals or punctuation does not make a real quote look invented.
class _QuotedText {
  final String _input;
  final _letters = StringBuffer();

  /// For each code unit in [_letters], the character it came from.
  final _spans = <QuoteSpan>[];

  _QuotedText(this._input) {
    var start = 0;
    for (final rune in _input.runes) {
      final character = String.fromCharCode(rune);
      final end = start + character.length;
      if (_wordCharacter.hasMatch(character)) {
        final lower = character.toLowerCase();
        _letters.write(lower);
        _spans.addAll(List.filled(lower.length, (start: start, end: end)));
      }
      start = end;
    }
  }

  /// The first place at or after [from] where [quote] stands, or null.
  QuoteSpan? find(String quote, {int from = 0}) {
    final wanted = [
      for (final rune in quote.runes)
        if (_wordCharacter.hasMatch(String.fromCharCode(rune)))
          String.fromCharCode(rune).toLowerCase(),
    ].join();
    if (wanted.isEmpty) return null;
    var first = _spans.indexWhere((span) => span.start >= from);
    if (first < 0) return null;
    final letters = _letters.toString();
    while ((first = letters.indexOf(wanted, first)) >= 0) {
      final span = (
        start: _spans[first].start,
        end: _spans[first + wanted.length - 1].end,
      );
      if (!_cutsNumber(span) && !_startsInWord(span)) {
        final end = _wordEnd(span);
        if (end != null) return (start: span.start, end: end);
      }
      first++;
    }
    return null;
  }

  /// Whether [span] starts or ends inside a number: "5 min" is no quote of
  /// "15 min" or "1.5 min".
  bool _cutsNumber(QuoteSpan span) =>
      _numberGoesOn.hasMatch(_input.substring(0, span.start)) &&
          _startsWithDigit.hasMatch(_input.substring(span.start)) ||
      _endsWithDigit.hasMatch(_input.substring(0, span.end)) &&
          _numberComesOn.hasMatch(_input.substring(span.end));

  static final _numberGoesOn = RegExp(r'\p{N}[.,:]?$', unicode: true);
  static final _startsWithDigit = RegExp(r'^\p{N}', unicode: true);
  static final _endsWithDigit = RegExp(r'\p{N}$', unicode: true);
  static final _numberComesOn = RegExp(r'^[.,:]?\p{N}', unicode: true);

  /// "row" is no quote of "narrow".
  bool _startsInWord(QuoteSpan span) =>
      _endsWithLetter.hasMatch(_input.substring(0, span.start)) &&
      _startsWithLetter.hasMatch(_input.substring(span.start));

  /// Where the last word of [span] ends: a quote may lack its ending. Null
  /// when too little of that word was quoted: "1 h" is no quote of "1 hike".
  int? _wordEnd(QuoteSpan span) {
    final rest = _startOfWord.stringMatch(_input.substring(span.end)) ?? '';
    if (rest.isEmpty) return span.end;
    final before = _input.substring(0, span.end);
    if (_joinedEnd.hasMatch(before)) return span.end;
    final quoted = _endOfWord.stringMatch(before) ?? '';
    return quoted.length < 3 ? null : span.end + rest.length;
  }

  static const _letter = '(?![$_joinedScripts])[\\p{L}\\p{M}]';
  static final _endsWithLetter = RegExp('$_letter\$', unicode: true);
  static final _startsWithLetter = RegExp('^$_letter', unicode: true);
  static final _startOfWord = RegExp('^(?:$_letter)+', unicode: true);
  static final _endOfWord = RegExp('(?:$_letter)+\$', unicode: true);
  static final _joinedEnd = RegExp('[$_joinedScripts]\$', unicode: true);

  /// [quote] in or after [span], else anywhere: "20 min each" may stand
  /// beside the words of the activity.
  QuoteSpan? findNear(String? quote, QuoteSpan span) =>
      quote == null ? null : find(quote, from: span.start) ?? find(quote);
}
