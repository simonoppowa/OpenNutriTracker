part of 'meal_text_parser.dart';

/// The pieces [parseMealText] reads one by one: those of [_segment], cut
/// again where a sentence ends and without the punctuation that ends it.
///
/// iOS dictation punctuates what it hears: `200 g rice. 150 g chicken.` was
/// one row, and `Black coffee.` did not find the user's own "Black coffee".
///
/// Kept out of [_segment], which a model's reply is checked by as well.
List<String> _sentences(String input) => [
  for (final line in input.split('\n'))
    for (final segment in _segment(line))
      for (final sentence in _splitSentences(
        segment,
        isPunctuated: _withoutStop(line.trimRight()) != line.trimRight(),
      ))
        _withoutStop(sentence),
];

/// A full stop is also how a word is shortened: `2 tbsp. sugar`, `ca. 200 g`,
/// `St. Galler Bratwurst`. So it separates only between two foods, after what
/// is no abbreviation, and before
///
/// * a number, `200 g rice. 150 g chicken`, or
/// * a capital, `Two eggs. Black coffee.`, in a line that ends as a sentence
///   too ([isPunctuated]). `ital. Salami` does not.
///
/// Anything else stays in one piece, as `!` and `?` do under the same rule.
/// The Chinese `。` shortens nothing and always separates.
List<String> _splitSentences(String segment, {required bool isPunctuated}) {
  final sentences = <String>[];
  var start = 0;
  for (final stop in _stop.allMatches(segment)) {
    if (stop[0] != '。') {
      final next = segment.substring(
        stop.end,
        min(stop.end + _reach, segment.length),
      );
      final startsAnother =
          _startsWithNumber.hasMatch(next) ||
          isPunctuated && _startsWithCapital.hasMatch(next);
      if (!startsAnother ||
          _isOnlyAnAmount.hasMatch(next) ||
          !_endsAFood(
            segment.substring(max(start, stop.start - _reach), stop.start),
          )) {
        continue;
      }
    }
    sentences.add(segment.substring(start, stop.end).trim());
    start = stop.end;
  }
  sentences.add(segment.substring(start).trim());
  return sentences.where((sentence) => sentence.isNotEmpty).toList();
}

/// How far to look around a stop. Enough for an amount and the word beside
/// it, and it keeps a long pasted text from being read anew at every stop.
const _reach = 48;

final _stop = RegExp(r'[.!?](?=\s)|。');
final _startsWithNumber = RegExp('^\\s*[¿¡]?(?:\\d|$_fraction)');
final _startsWithCapital = RegExp(r'^\s*[¿¡]?\p{Lu}', unicode: true);

/// `200 g.` or `200.`, up to the end or the next stop: the amount of the food
/// before it, as in `Rice. 200 g.`
final _isOnlyAnAmount = RegExp(
  '^\\s*(?:$_anyNumber)\\s*(?:$_unitName)?\\s*(?:[.!?](?:\\s|\$)|\$)',
  caseSensitive: false,
  unicode: true,
);

final _amountAtEnd = RegExp(
  '(?<![\\d.,/])(?:$_anyNumber)\\s*$_unitName\$',
  caseSensitive: false,
  unicode: true,
);

/// True when [text], which stands before a stop, ends in a food or in its
/// amount, `Rice 200 g`, and not in an abbreviation or an amount alone.
bool _endsAFood(String text) {
  final amount = _amountAtEnd.firstMatch(text);
  if (amount != null) {
    return FoodNameValidator.isValid(text.substring(0, amount.start));
  }
  return !_endsInAbbreviation(text);
}

/// Told by its looks where that is possible: one or two letters (`St`, `ca`,
/// `EL`), no vowel (`tbsp`, `Pck`, but not `M&M's`), or a stop inside (`z.B`).
/// A number counts as one too, as in `1. 2 eggs`. Taken for an abbreviation by
/// mistake, a food only stays joined to the next.
bool _endsInAbbreviation(String text) {
  final word = text.split(RegExp(r'\s')).last;
  if (_shortFoods.hasMatch(word)) return false;
  return word.contains('.') ||
      !_wordEnd.hasMatch(text) ||
      !_vowel.hasMatch(word) ||
      _abbreviations.hasMatch(word);
}

final _wordEnd = RegExp(r"[\p{L}\p{M}'’]{3}$", unicode: true);
final _vowel = RegExp(
  '[aeiouyàáâãäåæèéêëěęąìíîïıòóôõöøőœùúûüůűýаеёиіїоуыэюяє&]',
  caseSensitive: false,
  unicode: true,
);

/// Egg and tea, and the Turkish water and meat.
final _shortFoods = RegExp('^(?:ei|t[éè]|su|et)\$', caseSensitive: false);

/// Those that look like a word: about how much, how it is prepared or packed,
/// and the titles in brand and dish names.
final _abbreviations = RegExp(
  '(?<!\\p{L})(?:app?ro?x|appr|ungef|circ|cca|okol|max|maks|min|прибл|прим'
  '|gem|geh|getr|gek|ger|gestr|ital|franz|griech|inkl|incl|evtl|org'
  '|cdas?|cdtas?|cucch|opak|paq|пач|бут|упак'
  '|prof|gen|capt|bros|sta|ste|sra|srta|inc)\$',
  caseSensitive: false,
  unicode: true,
);

/// [text] without the `.`, `!` or `?` at its end, and without the Spanish
/// mark that opens such a sentence: `¿2 huevos?`.
///
/// The stop of `J.D.` stays, and punctuation alone is left to be refused.
String _withoutStop(String text) {
  var end = text.length;
  while (end > 0 && '.!?…。！？ '.contains(text[end - 1])) {
    end--;
  }
  if (end == 0 || end == text.length) return text;
  if (_initials.hasMatch(text.substring(max(0, end - 8)))) return text;
  return text.substring(0, end).replaceFirst(RegExp(r'^\s*[¿¡]'), '');
}

final _initials = RegExp(r'(?<!\p{L})(?:\p{L}\.){2,}$', unicode: true);

/// The food of `Rice. 200 g`, whose amount came as a sentence of its own.
/// `Reis ca.` keeps its stop.
String _withoutStopBeforeAmount(String food) {
  final bare = _withoutStop(food);
  return bare == food || _endsInAbbreviation(bare) ? food : bare;
}
