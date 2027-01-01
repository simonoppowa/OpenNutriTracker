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
/// Some right answers are held back as well: to an amount in words (`two
/// kg`), to `2 libras`, which is not the same everywhere, and to an amount
/// inside a phrase while [textStatesAUnit] sees no unit in the line. That
/// costs a tap; a wrong answer passed on would go unnoticed.
///
/// What still passes is a pack size beside a count in words: 330 ml for
/// `zwei Dosen Cola 330 ml`. In digits (`2 Dosen`) the count is seen.
List<ParsedMealItem> _heldToLine(List<ParsedMealItem> candidates, String line) {
  // The patterns try every space of a run anew: 20,000 of them, in a pasted
  // text, took seconds. A line break still separates.
  line = _halfWidth(line).replaceAllMapped(
    RegExp(r'\s{2,}'),
    (run) => run[0]!.contains('\n') ? '\n' : ' ',
  );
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

  int timesStated(double count) =>
      stated.counts.where((c) => c == count).length;
  int rowsCounting(double count) =>
      candidates.where((c) => !isMeasured(c) && c.quantity == count).length;

  // Stated, but in fewer rows than in the line: the unit may have gone
  // missing from one of the others.
  final unreported = {
    for (final amount in stated.amounts)
      if (claiming([amount]).length <
          stated.amounts.where((a) => a.isSameAs(amount)).length)
        amount,
  };
  // The same for counts. The 2 of `2 dl milk` may be in a row as well, and
  // that row reports no other 2.
  final unreportedCounts = {
    for (final count in stated.counts.toSet())
      if (rowsCounting(count) <
          timesStated(count) +
              unreported.where((a) => a.numbers.contains(count)).length)
        count,
  };

  // `2 Dosen Cola 330 ml` came back as 330 ml, with the 2 in no row: that is
  // one can, and not all of it. The 2 of `2 Eier` is another one.
  bool isPackSize(_StatedAmount amount) =>
      amount.countsBeside.any(unreportedCounts.contains);

  // `1 kg 200 g` came back as 1000 g, with the 200 in no row.
  bool isPartOfMore(_StatedAmount amount) =>
      amount.otherParts.any(unreported.contains);

  // One stated amount backs one row. With `1 l` in two rows and once in the
  // line, one of them is made up and nothing says which. A pack size or a
  // part backs none.
  bool isConfirmed(ParsedMealItem item) {
    final amounts = [
      for (final amount in backing(item))
        if ((statesAUnit || amount.isPastTheParser) &&
            !isPackSize(amount) &&
            !isPartOfMore(amount))
          amount,
    ];
    return amounts.isNotEmpty && claiming(amounts).length <= amounts.length;
  }

  // A made-up `1 l` does not account for the `two kg` of another row.
  final unbacked = [
    for (final item in candidates)
      if (isMeasured(item) && backing(item).isEmpty) _baseOf(item.unit!),
  ];
  final isAnyUnreported =
      unreported.isNotEmpty ||
      stated.inWords.any(
        (base) =>
            stated.inWords.where((b) => b == base).length >
            unbacked.where((b) => b == base).length,
      );

  // `2 eggs` states a 2 that is a count, for one row.
  bool isStatedCount(double quantity) =>
      timesStated(quantity) >= rowsCounting(quantity);

  bool isUnconfirmed(ParsedMealItem item) {
    final quantity = item.quantity;
    if (quantity == null) return false;
    if (isMeasured(item)) return !isConfirmed(item);
    return unreported.any((a) => a.numbers.contains(quantity)) ||
        isAnyUnreported && !isStatedCount(quantity);
  }

  return [
    for (final item in candidates)
      if (isMeasured(item)
          ? isConfirmed(item)
          : statesAUnit && !isUnconfirmed(item))
        item
      else
        ParsedMealItem(
          query: item.query,
          userQuery: item.userQuery,
          quantity: item.quantity,
          portion: item.portion,
          unitUnconfirmed: isUnconfirmed(item),
        ),
  ];
}

/// What a line says in numbers.
class _StatedAmounts {
  /// The weights and volumes with their number in digits.
  final List<_StatedAmount> amounts;

  /// The others, with no number that is read, as `g` or `ml`: the kg of
  /// `two kg`.
  final List<String> inWords;

  /// The other numbers in digits: the 2 of `2 eggs`, but no `2%` or `2-3`.
  final List<double> counts;

  const _StatedAmounts(this.amounts, this.inWords, this.counts);

  /// Segment by segment, so the comma in `2 Eier,100g Toast` separates
  /// rather than belongs to a number.
  factory _StatedAmounts.of(String line) {
    final amounts = <_StatedAmount>[];
    final counts = <double>[];
    final inWords = <String>[];
    for (final segment in _segment(line)) {
      // Filled below, once the amounts are out of the segment.
      final countsBeside = <double>[];
      final matches = _amountMatches(segment).toList();
      final hasLooseFactor = _looseFactorCheck(segment, matches);
      final between = StringBuffer();
      _StatedAmount? previous;
      var previousEnd = 0;
      for (final match in matches) {
        final amount = _StatedAmount.from(
          match,
          segment,
          countsBeside,
          hasLooseFactor: hasLooseFactor(match),
        );
        final gap = segment.substring(previousEnd, match.start);
        if (previous case final before?
            when gap.trim().isEmpty &&
                before.unitWord != amount.unitWord &&
                _baseOf(before.unit) == _baseOf(amount.unit)) {
          before.otherParts.add(amount);
          amount.otherParts.add(before);
        }
        previous = amount;
        previousEnd = match.end;
        amounts.add(amount);
        between.write('$gap ; ');
      }
      between.write(segment.substring(previousEnd));
      final rest = between.toString();
      for (final word in _unitWord.allMatches(rest)) {
        if (_measureNamed(word[0]!) != null) inWords.add(_baseOf(word[0]!));
      }
      final segmentCounts = [
        for (final m in _countPattern.allMatches(rest)) _readNumber(m[0]!),
      ];
      counts.addAll(segmentCounts);
      countsBeside.addAll(segmentCounts.where((count) => count != 1));
    }
    return _StatedAmounts(amounts, inWords, counts);
  }
}

/// A weight or volume with its number in digits.
class _StatedAmount {
  /// What it adds up to, in [unit], or null when that is not known: `drei x
  /// 330 ml`, or `2 libras`, which is not the same everywhere.
  final double? quantity;
  final String unit;

  /// [unit] as the line spells it.
  final String unitWord;

  /// The numbers a reply may take out of it: 3, 330 and 990 for `3 x 330 ml`.
  final Set<double> numbers;

  /// Counts in the same part of the line, other than 1: the 2 of `2 Dosen
  /// Cola 330 ml`.
  final List<double> countsBeside;

  /// The amounts right against this one, of the same kind in another unit:
  /// the 200 g of `1 kg 200 g`.
  final List<_StatedAmount> otherParts = [];

  /// True for an amount at either end of its part of the line, where the
  /// parser looks for one, that is written in a way it does not read:
  /// `500 mg Salz`, `1/12 l Milch`. [textStatesAUnit] cannot vouch for it.
  final bool isPastTheParser;

  _StatedAmount(
    this.quantity,
    this.unit,
    this.numbers, {
    required this.unitWord,
    required this.countsBeside,
    required this.isPastTheParser,
  });

  /// From a [match] of [_amountMatches] in [segment].
  static _StatedAmount from(
    RegExpMatch match,
    String segment,
    List<double> countsBeside, {
    required bool hasLooseFactor,
  }) {
    final (perUnit, unit) = _measureNamed(match[3]!)!;

    final each = _readNumberOf(match[3]!, match[2]!);
    final factors = [
      for (final factor in [match[1], match[5]])
        if (factor != null) _parseQuantity(factor),
    ];
    final before = segment.substring(0, match.start);
    final after = segment.substring(match.end);
    // Not `3x Cola 330 ml`, nor a second factor: more than is read here.
    final isWhole = factors.length < 2 && !hasLooseFactor;
    final total = factors.fold(each, (product, factor) => product * factor);
    final quantity = isWhole && perUnit != null ? total * perUnit : null;
    return _StatedAmount(
      quantity,
      unit,
      {
        each,
        total,
        ...factors,
        if (quantity != null) _baseAmount(quantity, unit)!.$1,
      },
      unitWord: match[3]!.toLowerCase(),
      countsBeside: countsBeside,
      isPastTheParser:
          (before.trim().isEmpty || after.trim().isEmpty) &&
          !(_parserUnit.hasMatch(match[3]!) &&
              _parserNumber.hasMatch(match[2]!)),
    );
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
      // An infinite one, out of hundreds of digits, is as near to any reply.
      return amount.isFinite &&
          (reply.$2 == base || reply.$2 == 'g/ml') &&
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

/// `g` or `ml` for a unit [_isMeasure] knows, whichever of the two it is.
String _baseOf(String unit) {
  final name = unit.trim().toLowerCase();
  final listed = _measureNamed(name)?.$2 ?? name;
  return _baseAmount(1, listed)!.$2;
}

/// The usual names of weights and volumes in the languages the app ships, and
/// what one of each is in a unit the app converts. Null where that differs by
/// country.
///
/// The one list of units: [parseMealText] reads amounts by it, a unit is
/// converted by it, and a model's reply is checked against the line by it. A
/// name missing here is taken for a count. `pint` and `quart` are left out on
/// purpose: a pint of beer is counted, like a glass. So is `两`, which is also
/// the word for two.
///
/// The endings of a gram are spelled out, because `Grammelknödel` and
/// `gramigna` are dishes. `[iİ]` is for Turkish capitals, `LİTRE`.
const _measureNames = <(String, double?, String)>[
  (
    'g|gr|gms?|克|公克|г|гр|грам$_ending'
        '|gram(?:s|as?|os?|[iuyůı]|[oó]w|ov|em|l[ıi]k)?'
        '|gramm(?:es?|[aio]|os|ot|nyi)?',
    1,
    'g',
  ),
  (
    'kgs?|k[iİí]l(?:os?|[óaá])?|chil[io]'
        '|(?:k[iİ]logram|килограм|кілограм)$_ending',
    1,
    'kg',
  ),
  ('千克|公斤|кг|кило|кіло', 1, 'kg'),
  ('mg|(?:mil+igram|миллиграм|міліграм)$_ending', 0.001, 'g'),
  ('d[ak]g|dek[aio]?|dekagram$_ending', 10, 'g'),
  ('ett[oi]', 100, 'g'),
  ('mls?|cc|毫升|мл|(?:m[iİ]l+[iİ]l+[iİ]t|миллилит|мілілі)$_ending', 1, 'ml'),
  (
    'cl|厘升|centi|(?:[cz]ent[iy]l+it|sant[iİ]l[iİ]t|сантил[иі]т)$_ending',
    10,
    'ml',
  ),
  (
    'dl|dcl|deci|дл|分升|(?:d[eé][czs][iİy]l+[iİ]t|децил[иі]т)$_ending',
    100,
    'ml',
  ),
  // `Literflasche` is a litre, and the Polish `literatka` a small glass.
  ('l|lt|升|公升|л|(?:l[iİ]ter(?!a)|l[iİ]tr|литр|літр)$_ending', 1, 'l'),
  ('lbs?|pounds?|磅(?!蛋糕)', 1, 'lb'),
  (
    'oz|ounces?|unzen?|unc(?:[aeií]|ia|j[aeię])|унц$_ending|onci[ae]'
        '|盎司|安士',
    1,
    'oz',
  ),
  (_fluidOunce, 1, 'fl.oz'),
  // Half a kilo, unlike the pound of any other language here.
  ('pfund', 500, 'g'),
  ('funt$_ending|фунт$_ending|font|libbr[ae]|libras?|斤', null, 'g'),
  // A square of chocolate in Spain, and 100 g in the Netherlands.
  ('onzas?|ons', null, 'g'),
];

final _measures = <(RegExp, double?, String)>[
  for (final (names, perUnit, unit) in _measureNames)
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

/// The rest of a word, whatever it is.
const _ending = '(?:$_spacedLetter)*';
const _hanUnit = '毫升|厘升|分升|千克|公斤|公克|公升|盎司|安士|磅(?!蛋糕)|克|升|斤';
const _fluidOunce = r'fl(?:uid)?\.?\s*(?:oz|ounces?)';
const _unsigned = r'\d+(?:[.,]\d+)?';

/// With the last one a Cyrillic letter, as a Russian keyboard has it.
const _times = '[x×*х]';

/// Every sign [_fraction] matches.
const _fractions = {
  '½': 1 / 2, '¼': 1 / 4, '¾': 3 / 4, '⅓': 1 / 3, '⅔': 2 / 3, //
  '⅕': 1 / 5, '⅖': 2 / 5, '⅗': 3 / 5, '⅘': 4 / 5, '⅙': 1 / 6, '⅚': 5 / 6,
  '⅛': 1 / 8, '⅜': 3 / 8, '⅝': 5 / 8, '⅞': 7 / 8, //
  '⅐': 1 / 7, '⅑': 1 / 9, '⅒': 1 / 10,
};

/// `1½`, `1 1/2` and `1/2` besides [_unsigned].
const _anyNumber =
    '(?:\\d+\\s*)?$_fraction|(?:\\d+\\s+)?\\d+/[1-9]\\d*|$_unsigned';

final _parserNumber = RegExp('^$_unsigned\$');
final _parserUnit = RegExp(
  '^$_unitName\$',
  caseSensitive: false,
  unicode: true,
);

/// A number as [_anyNumber] matches it.
double _readNumber(String raw) {
  if (!raw.contains(RegExp('$_fraction|/'))) return _parseQuantity(raw);
  final mixed = RegExp(
    '^(\\d+)??\\s*(?:($_fraction)|(\\d+)/(\\d+))\$',
  ).firstMatch(raw)!;
  // As doubles: a pasted line may hold more digits than an integer takes.
  final whole = mixed[1] == null ? 0 : double.parse(mixed[1]!);
  return whole +
      (_fractions[mixed[2]] ??
          double.parse(mixed[3]!) / double.parse(mixed[4]!));
}

/// [number] as it is meant before [unitWord]: `1,000 g` is a thousand, and
/// `1.500 kg` is one and a half.
double _readNumberOf(String? unitWord, String number) {
  final isSmallUnit = switch (_measureNamed(unitWord ?? '')) {
    (final perUnit?, 'g' || 'ml') => perUnit <= 1,
    _ => false,
  };
  return isSmallUnit && RegExp(r'^[1-9]\d{0,2}[.,]\d{3}$').hasMatch(number)
      ? double.parse(number.replaceAll(RegExp('[.,]'), ''))
      : _readNumber(number);
}

/// `330 ml`, `3 x 330 ml` or `330 ml x 3`: factor, number, unit, and the `x 3`
/// with its factor. A hyphen may join number and unit, as in `a 12-oz steak`.
/// The unit is any word, for [_amountMatches] to tell.
///
/// Not after a letter, a digit or a separator, so neither `B12 g` nor the
/// ends of `.5 l` and `1/2 l` are amounts.
final _amountPattern = RegExp(
  '(?<![\\d.,/]|$_spacedLetter)'
  '(?:($_unsigned)\\s*$_times\\s*)?($_anyNumber)(?:\\s*|[-‐‑])'
  '($_fluidOunce|(?:$_spacedLetter)+|$_hanUnit)'
  '(\\s*$_times\\s*($_unsigned)(?![\\d.,/]))?',
  caseSensitive: false,
  unicode: true,
);

/// The matches of [_amountPattern] in [segment] that name a weight or volume.
///
/// Any other word gives back the `x 330` it took: in `2 Dosen x 330 ml` that
/// belongs to the millilitres.
Iterable<RegExpMatch> _amountMatches(String segment) sync* {
  var from = 0;
  while (true) {
    final match = _amountPattern.allMatches(segment, from).firstOrNull;
    if (match == null) return;
    if (_measureNamed(match[3]!) != null) {
      yield match;
      from = match.end;
    } else {
      from = match.end - (match[4]?.length ?? 0);
    }
  }
}

/// A multiplier outside an amount: the `3x` of `3x Cola 330 ml`, the `x` of
/// `drei x 330 ml`.
final _looseFactor = RegExp(
  '\\d\\s*$_times(?!\\p{L})|(?<!\\p{L})$_times\\s*(?:\\d|\$)',
  caseSensitive: false,
  unicode: true,
);

/// Tells for one of the [amounts] of [segment] whether a [_looseFactor] may
/// belong to it.
///
/// The factors of the other amounts are none: in `2 x 100 g pasta and 2 g
/// salt` the `2 x` says nothing about the salt. So only the text between the
/// amounts is searched, each piece once.
bool Function(Match amount) _looseFactorCheck(
  String segment,
  List<Match> amounts,
) {
  // Where the piece before each amount starts, and the last piece.
  final starts = [0, for (final amount in amounts) amount.end];
  final last = segment.substring(starts.last);
  var loose = _looseFactor.hasMatch(last) ? 1 : 0;
  // An `x` at the end of a piece multiplies the amount after it, and no other.
  final endsInFactor = <int>{};
  for (final (i, amount) in amounts.indexed) {
    final piece = segment.substring(starts[i], amount.start);
    if (_looseFactor.hasMatch('$piece;')) {
      loose++;
    } else if (_looseFactor.hasMatch(piece)) {
      endsInFactor.add(amount.start);
    }
  }
  return (amount) => loose > 0 || endsInFactor.contains(amount.start);
}

/// A word that may be a unit without a number that was read. A single letter
/// only after a numeral, `½ l` or `两升`, or as a small letter on its own after
/// a word, `two l`: `l'olio` and `Menü L` have one too, and `巧克力` holds the
/// sign for a gram.
final _unitWord = RegExp(
  '(?<!$_spacedLetter)(?:$_spacedLetter){2,}'
  '|(?<=[\\d½¼¾⅓⅔]\\s*)$_spacedLetter(?!$_spacedLetter)'
  '|(?<=$_spacedLetter\\s+)[glгл](?=\\s|\$)'
  '|(?<=[\\d½¼¾⅓⅔半一二两三四五六七八九十百千]\\s*)(?:$_hanUnit)',
  unicode: true,
);

/// A number that stands for itself: not the `12` of `B12`, `7up`, a share
/// (`3,5%`) or the start of a range (`2-3`, or `2-;` once the amount after it
/// is out). `2xBier` is two.
final _countPattern = RegExp(
  '(?<![\\d.,/]|$_spacedLetter)(?:$_anyNumber)'
  '(?![\\d/]|[.,]\\d|\\s*%|\\s*[-–]\\s*[\\d;]|(?!$_times)$_spacedLetter)',
  unicode: true,
);
