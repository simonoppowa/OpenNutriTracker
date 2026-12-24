part of 'meal_text_parser.dart';

/// Checks a model's reply against the typed [line] it was given. #1759.
///
/// A weight or volume is kept only if the line states that amount: a unit
/// elsewhere in it says nothing about this one. `ein Glas Milch, 100g Toast`
/// came back with `1 l` of milk, and the toast's grams let it through.
///
/// One that is not kept loses its unit but not its number, and the item is
/// marked [ParsedMealItem.unitUnconfirmed]. So is a number the reply took out
/// of a weight or volume without naming its unit, `2` for `2 dl milk`: the
/// prompt tells a model to do that with a unit it has no name for. Neither is
/// a count, and both were logged as one.
///
/// Any other unit counts things, so without it the number is still a count:
/// `Glas`, for `ein Glas Milch`.
///
/// Two right answers are held back as well: to an amount in words (`two kg`),
/// which is not read, and to any amount in a line [textStatesAUnit] sees none
/// in. That costs a tap; a wrong answer passed on would go unnoticed.
List<ParsedMealItem> _heldToLine(List<ParsedMealItem> candidates, String line) {
  final stated = _StatedAmounts.of(line);
  final statesAUnit = textStatesAUnit(line);

  List<_StatedAmount> backing(ParsedMealItem item) => [
    for (final amount in stated.amounts)
      if (amount.isAmountOf(item)) amount,
  ];
  Iterable<ParsedMealItem> claiming(List<_StatedAmount> amounts) =>
      candidates.where((item) => amounts.any((a) => a.isAmountOf(item)));

  bool isMeasured(ParsedMealItem item) =>
      item.unit != null && _isMeasure(item.unit!);

  // One stated amount backs one row. With `1 l` in two rows and once in the
  // line, one of them is made up and nothing says which.
  bool isConfirmed(ParsedMealItem item) {
    final amounts = backing(item);
    return statesAUnit &&
        amounts.isNotEmpty &&
        claiming(amounts).length <= amounts.length;
  }

  // Stated, but in fewer rows than in the line: the unit may have gone
  // missing from one of the others.
  final unreported = {
    for (final amount in stated.amounts)
      if (claiming([amount]).length <
          stated.amounts.where((a) => a.isSameAs(amount)).length)
        ...amount.numbers,
  };
  final inWordsUnreported =
      stated.inWords >
      candidates.where((c) => isMeasured(c) && backing(c).isEmpty).length;

  // `2 eggs` states a 2 that is a count, for one row.
  bool isStatedCount(double quantity) =>
      stated.counts.where((count) => count == quantity).length >=
      candidates.where((c) => !isMeasured(c) && c.quantity == quantity).length;

  bool isUnconfirmed(ParsedMealItem item) {
    final quantity = item.quantity;
    if (quantity == null) return false;
    if (isMeasured(item)) return !isConfirmed(item);
    return (inWordsUnreported || unreported.contains(quantity)) &&
        !isStatedCount(quantity);
  }

  return [
    for (final item in candidates)
      if (isUnconfirmed(item) || !statesAUnit)
        ParsedMealItem(
          query: item.query,
          quantity: item.quantity,
          portion: item.portion,
          unitUnconfirmed: isUnconfirmed(item),
        )
      else
        item,
  ];
}

/// What a line says in numbers.
class _StatedAmounts {
  /// The weights and volumes with their number in digits.
  final List<_StatedAmount> amounts;

  /// How many more it has without one that is read: `two kg`, `½ l`.
  final int inWords;

  /// The other numbers in digits: the 2 of `2 eggs`.
  final List<double> counts;

  const _StatedAmounts(this.amounts, this.inWords, this.counts);

  /// Segment by segment, so the comma in `2 Eier,100g Toast` separates
  /// rather than belongs to a number.
  factory _StatedAmounts.of(String line) {
    final amounts = <_StatedAmount>[];
    final counts = <double>[];
    var inWords = 0;
    for (final segment in _segment(line)) {
      final rest = segment.replaceAllMapped(_amountPattern, (match) {
        final amount = _StatedAmount.from(match as RegExpMatch, segment);
        if (amount == null) return match[0]!;
        amounts.add(amount);
        return ' ; ';
      });
      inWords += _unitWord
          .allMatches(rest)
          .where((word) => _measureNamed(word[0]!) != null)
          .length;
      counts.addAll(
        _countPattern.allMatches(rest).map((m) => _parseQuantity(m[0]!)),
      );
    }
    return _StatedAmounts(amounts, inWords, counts);
  }
}

/// A weight or volume with its number in digits.
class _StatedAmount {
  /// What it adds up to, in [unit], or null when that is not known: `drei x
  /// 330 ml`, or `2 Pfund`, which is not the same everywhere.
  final double? quantity;
  final String unit;

  /// The numbers a reply may take out of it: 3, 330 and 990 for `3 x 330 ml`.
  final Set<double> numbers;

  const _StatedAmount(this.quantity, this.unit, this.numbers);

  /// Null when [match], out of [segment], ends in no unit of weight or volume.
  static _StatedAmount? from(RegExpMatch match, String segment) {
    final measure = _measureNamed(match[3]!);
    if (measure == null) return null;
    final (perUnit, unit) = measure;

    // `1,000 g` is a thousand, and `1.500 kg` is one and a half.
    final isGrouped =
        perUnit == 1 &&
        (unit == 'g' || unit == 'ml') &&
        RegExp(r'^[1-9]\d{0,2}[.,]\d{3}$').hasMatch(match[2]!);
    final each = isGrouped
        ? double.parse(match[2]!.replaceAll(RegExp('[.,]'), ''))
        : _parseQuantity(match[2]!);
    final factors = [
      for (final factor in [match[1], match[4]])
        if (factor != null) _parseQuantity(factor),
    ];
    // Not `3x Cola 330 ml`, nor a second factor: more than is read here.
    final isWhole =
        factors.length < 2 &&
        !_looseFactor.hasMatch(segment.substring(0, match.start)) &&
        !_looseFactor.hasMatch(segment.substring(match.end));
    final total = factors.fold(each, (product, factor) => product * factor);
    final quantity = isWhole && perUnit != null ? total * perUnit : null;
    return _StatedAmount(quantity, unit, {
      each,
      total,
      ...factors,
      if (quantity != null) _baseAmount(quantity, unit)!.$1,
    });
  }

  /// True when [item] is this amount, in this unit or converted: a model may
  /// answer `2 kg` with 2000 g.
  bool isAmountOf(ParsedMealItem item) {
    final itemQuantity = item.quantity;
    final itemUnit = item.unit?.toLowerCase();
    if (quantity == null || itemQuantity == null || itemUnit == null) {
      return false;
    }
    final reply = _baseAmount(itemQuantity, itemUnit);
    if (reply == null) return false;
    // `1 lb` is 453.59 g, and a model may well say 450. Between metric units
    // nothing needs rounding.
    final tolerance = _imperial.contains(unit) == _imperial.contains(itemUnit)
        ? 1e-6
        : 0.015;
    // A drink's fluid ounces are often written `oz`.
    return [unit, if (unit == 'oz') 'fl.oz'].any((statedUnit) {
      final (amount, base) = _baseAmount(quantity!, statedUnit)!;
      return (reply.$2 == base || reply.$2 == 'g/ml') &&
          (reply.$1 - amount).abs() <= amount * tolerance;
    });
  }

  bool isSameAs(_StatedAmount other) =>
      identical(this, other) ||
      isAmountOf(
        ParsedMealItem(query: '', quantity: other.quantity, unit: other.unit),
      );
}

const _imperial = {'lb', 'oz', 'fl.oz'};

/// [quantity] in `g`, `ml` or `g/ml`, or null for a unit the app cannot
/// convert.
(double, String)? _baseAmount(double quantity, String unit) {
  final (amount, base) = _normalizeUnitAndQuantity(quantity, unit);
  return switch (base) {
    'g' || 'ml' || 'g/ml' => (amount, base),
    // As in `UnitCalc`, which would bring Flutter into this file.
    'oz' => (amount * 28.3495, 'g'),
    'fl.oz' => (amount * 29.5735, 'ml'),
    _ => null,
  };
}

/// True for a unit of weight or volume in a reply, which is not bound to the
/// schema's list: `2 dl` is no more a count than `2 l`.
bool _isMeasure(String unit) {
  final name = unit.trim().toLowerCase();
  return name == 'g/ml' || _measureNamed(name) != null;
}

/// Weights and volumes by name, in the languages the app ships, and what one
/// of each is in a unit the app converts. Null where that differs by country.
///
/// Only for checking a reply, never for reading an amount: [parseMealText]
/// has no word list (#600). A name missing here is taken for a count, as
/// every unknown unit was before. `pint` is left out on purpose: a pint of
/// beer is counted, like a glass.
final _measures = <(RegExp, double?, String)>[
  for (final (names, perUnit, unit) in <(String, double?, String)>[
    (r'g|gr|gms?|克|г|гр|(?:gram|грам)\p{L}*', 1, 'g'),
    (r'kg|kilos?|(?:kilogram|килограм|кілограм)\p{L}*', 1, 'kg'),
    (r'千克|公斤|кг|кило|кіло', 1, 'kg'),
    (r'mg|(?:mil+igram|миллиграм|міліграм)\p{L}*', 0.001, 'g'),
    (r'd[ak]g|dek[ai]|dekagram\p{L}*', 10, 'g'),
    (r'ett[oi]', 100, 'g'),
    (r'ml|mls|cc|毫升|мл|(?:mil+il+it|миллилит|мілілі)\p{L}*', 1, 'ml'),
    (r'cl|(?:[cz]entil+it)\p{L}*', 10, 'ml'),
    (r'dl|(?:de[czs]il+it)\p{L}*', 100, 'ml'),
    (r'l|lt|升|公升|л|(?:liter|litr|литр|літр)\p{L}*', 1, 'l'),
    (r'lbs?|pounds?', 1, 'lb'),
    (r'oz|ounces?', 1, 'oz'),
    (r'fl(?:uid)?\.?\s*(?:oz|ounces?)', 1, 'fl.oz'),
    (r'pfund|funt\p{L}*|фунт\p{L}*|font|libbr[ae]|libras?|斤', null, 'g'),
    (
      r'unzen?|unc(?:[aeií]|ia|j[aeię])|унц\p{L}*|onci[ae]|onzas?|ons',
      null,
      'g',
    ),
  ])
    (
      RegExp('^(?:$names)\$', caseSensitive: false, unicode: true),
      perUnit,
      unit,
    ),
];

(double?, String)? _measureNamed(String name) {
  // `fl. oz.` and `gr.`
  final bare = name.replaceFirst(RegExp(r'\.$'), '');
  for (final (names, perUnit, unit) in _measures) {
    if (names.hasMatch(bare)) return (perUnit, unit);
  }
  return null;
}

/// A letter of a script that puts spaces between words.
const _spacedLetter = '(?!$_unspacedScript)\\p{L}';
const _hanUnit = '毫升|千克|公斤|公升|克|升|斤';
const _unsigned = r'\d+(?:[.,]\d+)?';

/// `330 ml`, `3 x 330 ml` or `330 ml x 3`: factor, number, unit, factor.
/// The unit is any word, for [_measureNamed] to tell.
///
/// Not after a letter, a digit or a separator, so neither `B12 g` nor the
/// ends of `.5 l` and `1/2 l` are amounts.
final _amountPattern = RegExp(
  '(?<![\\d.,/]|$_spacedLetter)'
  '(?:($_unsigned)\\s*[x×*]\\s*)?($_unsigned)\\s*'
  '(fl\\.?\\s*oz|(?:$_spacedLetter)+|$_hanUnit)'
  '(?:\\s*[x×*]\\s*($_unsigned)(?![\\d.,/]))?',
  caseSensitive: false,
  unicode: true,
);

/// A multiplier outside an amount: the `3x` of `3x Cola 330 ml`, the `x` of
/// `drei x 330 ml`.
final _looseFactor = RegExp(
  r'\d\s*[x×*](?!\p{L})|(?<!\p{L})[x×*]\s*(?:\d|$)',
  caseSensitive: false,
  unicode: true,
);

/// A word that may be a unit without a number that was read. A single letter
/// only after a numeral, `½ l` or `两升`: `l'olio` has one too, and `巧克力`
/// holds the sign for a gram.
final _unitWord = RegExp(
  '(?<!$_spacedLetter)(?:$_spacedLetter){2,}'
  '|(?<=[\\d½¼¾⅓⅔]\\s*)$_spacedLetter(?!$_spacedLetter)'
  '|(?<=[\\d½¼¾⅓⅔半一二两三四五六七八九十百千]\\s*)(?:$_hanUnit)',
  unicode: true,
);

/// A number that stands for itself, not the `12` of `B12` or a half of `1/2`.
final _countPattern = RegExp(
  '(?<![\\d.,/]|$_spacedLetter)$_unsigned(?![\\d/]|[.,]\\d)',
  unicode: true,
);
