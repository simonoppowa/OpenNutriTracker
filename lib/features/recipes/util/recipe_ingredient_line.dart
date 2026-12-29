import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/add_meal/util/portion_match.dart';

/// A kitchen measure whose weight depends on the food in it.
enum KitchenMeasure {
  teaspoon(5, {'teaspoon', 'teaspoons', 'tsp'}),
  tablespoon(15, {'tablespoon', 'tablespoons', 'tbsp'}),
  cup(240, {'cup', 'cups'});

  /// Only used for foods measured in ml, and then still for the user to
  /// check: a cup is 237 to 250 ml depending on the country.
  final double ml;

  /// The words the food database uses for it in its portion labels.
  final Set<String> labelWords;

  const KitchenMeasure(this.ml, this.labelWords);
}

final _grams = <String, double>{
  for (final word in ['g', 'gr', 'gram', 'grams', 'gramm', 'gramme', 'grammes'])
    word: 1,
  for (final word in ['kg', 'kilogram', 'kilograms', 'kilogramm']) word: 1000,
  'mg': 0.001,
  for (final word in ['oz', 'ounce', 'ounces']) word: UnitCalc.ozToG(1),
  for (final word in ['lb', 'lbs', 'pound', 'pounds']) word: 453.59237,
};

final _millilitres = <String, double>{
  for (final word in ['ml', 'milliliter', 'milliliters']) word: 1,
  for (final word in ['millilitre', 'millilitres']) word: 1,
  'cl': 10,
  for (final word in ['dl', 'deciliter', 'deciliters', 'decilitre']) word: 100,
  for (final word in ['l', 'liter', 'liters', 'litre', 'litres']) word: 1000,
};

/// The spoon and cup words with one meaning. A German "Tasse" is left out:
/// it is not the cup of an English recipe.
const _measures = {
  'tsp': KitchenMeasure.teaspoon,
  'teaspoon': KitchenMeasure.teaspoon,
  'teaspoons': KitchenMeasure.teaspoon,
  'tl': KitchenMeasure.teaspoon,
  'teelöffel': KitchenMeasure.teaspoon,
  'tbsp': KitchenMeasure.tablespoon,
  'tbs': KitchenMeasure.tablespoon,
  'tablespoon': KitchenMeasure.tablespoon,
  'tablespoons': KitchenMeasure.tablespoon,
  'el': KitchenMeasure.tablespoon,
  'esslöffel': KitchenMeasure.tablespoon,
  'cup': KitchenMeasure.cup,
  'cups': KitchenMeasure.cup,
};

/// One ingredient text of an imported recipe ("2 EL Olivenöl"), split into
/// what to search for and what amount it states.
///
/// Sits in front of [parseMealText], which reads a line somebody typed into
/// the app and knows unit symbols only. A recipe also writes "½ cup", "2-3"
/// and "flour, sifted", and reading the "2" of "2 EL" as a count would
/// propose two servings.
class RecipeIngredientLine {
  /// As the file wrote it.
  final String text;

  /// What to search for, or null when the line names no food.
  final String? query;

  /// The stated amount: grams, millilitres, [measure]s or, with none of
  /// them, pieces. Null when the line states none, or an unclear one.
  final double? quantity;
  final KitchenMeasure? measure;
  final bool isGrams;
  final bool isMillilitres;

  /// False when the text says more about the amount than [quantity] holds:
  /// "about 200 g", "200 g flour, 2 eggs", "1 cup (plus 2 tbsp)". Such an
  /// amount is a starting point, never settled.
  final bool isClear;

  const RecipeIngredientLine._({
    required this.text,
    required this.query,
    this.quantity,
    this.measure,
    this.isGrams = false,
    this.isMillilitres = false,
    this.isClear = true,
  });

  /// For the resolver. A spoon or a piece is a count there, which makes it
  /// prefer foods that know what one weighs.
  ParsedMealItem? get searchItem => query == null
      ? null
      : ParsedMealItem(
          query: query!,
          quantity: quantity,
          unit: isGrams
              ? 'g'
              : isMillilitres
              ? 'ml'
              : null,
        );

  static const _number = r'(?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:[.,]\d+)?)';
  static final _leadingNumber = RegExp(
    '^($_number)(\\s*(?:-|–|—|to\\s|bis\\s)\\s*$_number)?\\s*(.*)\$',
  );
  static final _leadingUnit = RegExp(
    r'^(fl\.?\s?oz|\p{L}+)\.?(?=\s|/|$)(.*)$',
    caseSensitive: false,
    unicode: true,
  );

  static final _anyAmount =
      '$_number\\s*(?:fl\\.?\\s?oz|'
      '${[..._grams.keys, ..._millilitres.keys, ..._measures.keys].join('|')})'
      '\\.?(?!\\p{L})';

  /// An amount with a unit, wherever it stands in a line.
  static final _statedAmount = _pattern('(?<![\\p{L}\\d.,/])$_anyAmount');

  /// The same amount in another unit: "200 g/7 oz butter".
  static final _sameAmount = _pattern('^\\s*/\\s*$_anyAmount');

  /// More of it, or the other end of a range: "1 lb 8 oz", "1 cup + 2 tbsp",
  /// "200 g - 250 g".
  static final _furtherAmount = _pattern(
    '^\\s*(?:[-–—+&/]|(?:plus|and|und|or|oder|to|bis)\\s)?\\s*$_anyAmount',
  );

  /// "2 x 400 g".
  static final _times = _pattern('^[x×*]\\s*($_number)\\s*(.*)\$');
  static final _roughly = _pattern(
    '^(?:ca|circa|etwa|ungefähr|rund|about|around|approx|approximately|'
    'roughly|environ|~|≈)\\.?\\s*(?=\\d)',
  );
  static final _plusInBrackets = _pattern(r'\(\s*(?:\+|plus\s)');
  static final _digit = RegExp(r'\d');

  static RegExp _pattern(String source) =>
      RegExp(source, caseSensitive: false, unicode: true);

  factory RecipeIngredientLine.parse(String text) {
    var rest = _normalise(text);
    double? quantity;

    var isClear = !_plusInBrackets.hasMatch(text);
    if (_roughly.hasMatch(rest)) {
      isClear = false;
      rest = rest.replaceFirst(_roughly, '');
    }

    final number = _leadingNumber.firstMatch(rest);
    if (number != null) {
      rest = number[3]!;
      final isRange = number[2] != null;
      quantity = isRange ? null : _parseNumber(number[1]!);

      if (_times.firstMatch(rest) case final times?) {
        final each = _parseNumber(times[1]!);
        quantity = quantity == null || each == null ? null : quantity * each;
        rest = times[2]!;
      }

      final unit = _leadingUnit.firstMatch(rest);
      final word = unit?[1]!.toLowerCase();
      final ml = word != null && RegExp(r'^fl\.?\s?oz$').hasMatch(word)
          ? UnitCalc.flOzToMl(1)
          : _millilitres[word];
      final grams = _grams[word];
      final measure = _measures[word];
      if (grams != null || ml != null || measure != null) {
        final tail = unit![2]!.replaceFirst(_sameAmount, '');
        final amount = quantity == null || _furtherAmount.hasMatch(tail)
            ? null
            : _bounded(quantity * (grams ?? ml ?? 1));
        return RecipeIngredientLine._(
          text: text,
          query: _query(tail),
          quantity: amount,
          measure: amount == null ? null : measure,
          isGrams: amount != null && grams != null,
          isMillilitres: amount != null && ml != null,
          // Any other number may belong to the amount or to another food.
          isClear: isClear && !_digit.hasMatch(tail),
        );
      }
      if (quantity == null) {
        return RecipeIngredientLine._(text: text, query: _query(rest));
      }
    }

    final query = _query(rest);
    if (query == null) return RecipeIngredientLine._(text: text, query: null);

    // Everything else the app's own reader knows: "Butter 100g", "100克面粉".
    // Four decimals, since three would look like a thousands group: "100.000".
    final parsed = parseMealText(
      quantity == null
          ? rest.split(_separator).firstWhere(_letter.hasMatch)
          : '${quantity.toStringAsFixed(4)} $query',
    ).items;
    // Its amount was out of bounds, or there are two of them. The food is
    // still worth searching for.
    if (parsed.length != 1 ||
        quantity == null && _statedAmount.allMatches(rest).length > 1) {
      return RecipeIngredientLine._(text: text, query: query);
    }
    final item = parsed.single;
    final isOunces = item.unit == 'oz';
    return RecipeIngredientLine._(
      text: text,
      query: _query(item.query) ?? query,
      isClear:
          isClear &&
          !_digit.hasMatch(
            quantity == null ? rest.replaceFirst(_statedAmount, '') : rest,
          ),
      quantity: isOunces ? UnitCalc.ozToG(item.quantity!) : item.quantity,
      isGrams: item.unit == 'g' || isOunces,
      isMillilitres: item.unit == 'ml',
    );
  }

  static const _fractions = {
    '½': '1/2',
    '⅓': '1/3',
    '⅔': '2/3',
    '¼': '1/4',
    '¾': '3/4',
    '⅕': '1/5',
    '⅖': '2/5',
    '⅗': '3/5',
    '⅘': '4/5',
    '⅙': '1/6',
    '⅚': '5/6',
    '⅛': '1/8',
    '⅜': '3/8',
    '⅝': '5/8',
    '⅞': '7/8',
  };
  static const _raised = '⁰¹²³⁴⁵⁶⁷⁸⁹';
  static const _lowered = '₀₁₂₃₄₅₆₇₈₉';

  static String _normalise(String text) {
    final out = StringBuffer();
    var afterRaised = false;
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      final isRaised = _raised.contains(char);
      if (_fractions[char] case final fraction?) {
        out.write(' $fraction ');
      } else if (isRaised) {
        // "1¹/₂" is one and a half, not eleven halves.
        out.write('${afterRaised ? '' : ' '}${_raised.indexOf(char)}');
      } else if (_lowered.contains(char)) {
        out.write(_lowered.indexOf(char));
      } else {
        out.write(char == '⁄' ? '/' : char);
      }
      afterRaised = isRaised;
    }
    return out
        .toString()
        // Notes in brackets: "1 (14 oz) can", "butter (soft)".
        .replaceAll(RegExp(r'\([^)]*\)'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'^[\s\-–*•·▢☐]+'), '')
        .trim();
  }

  static double? _parseNumber(String raw) {
    // "1,000 g" and "1.000 g" are one gram in one language and a kilo in
    // another.
    if (RegExp(r'^[1-9]\d{0,2}[.,]\d{3}$').hasMatch(raw)) return null;
    var sum = 0.0;
    for (final part in raw.split(RegExp(r'\s+'))) {
      final fraction = part.split('/');
      final top = double.tryParse(fraction.first.replaceAll(',', '.'));
      final bottom = fraction.length > 1 ? double.tryParse(fraction[1]) : 1.0;
      if (top == null || bottom == null || bottom == 0) return null;
      sum += top / bottom;
    }
    return _bounded(sum);
  }

  /// The bounds the app applies to a typed amount.
  static double? _bounded(double value) =>
      value >= 0.001 && value <= 10000 ? value : null;

  static final _letter = RegExp(r'\p{L}', unicode: true);
  static final _separator = RegExp(r'[;+、，；]|(?<!\d),|,(?!\d)');

  /// What amounts and connecting words leave behind around a food's name.
  static final _leftoverStart = _pattern(
    '^(?:[\\s\\-–—+&/*~]+|(?:x|×|plus|and|und|or|oder|to|bis|of)\\s+|'
    '$_number\\s+)+',
  );
  static final _leftoverEnd = _pattern(r'\s+(?:je|à|each|@)$');

  /// Words that come before a food, so that the comma after them does not
  /// end its name: "boneless, skinless chicken breasts".
  static const _describing = {
    'boneless',
    'skinless',
    'large',
    'medium',
    'small',
    'fresh',
    'ripe',
    'raw',
    'unsalted',
    'große',
    'mittelgroße',
    'kleine',
    'frische',
    'reife',
  };

  /// The food in [rest], without amounts and without the preparation after a
  /// comma ("flour, sifted"). Null when no letter is left to search for.
  static String? _query(String rest) {
    final before = <String>[];
    for (final part in rest.replaceAll(_statedAmount, ' ').split(_separator)) {
      final food = part
          .replaceFirst(_leftoverStart, '')
          .replaceFirst(_leftoverEnd, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (!_letter.hasMatch(food)) continue;
      before.add(food);
      if (!food.toLowerCase().split(' ').every(_describing.contains)) break;
    }
    return before.isEmpty ? null : before.join(' ');
  }
}

/// What an ingredient line comes to on one particular food.
class ProposedAmount {
  /// In grams, in ml for a food measured in ml, or in servings for a food
  /// counted in them.
  final double value;

  /// False when the figure rests on an assumption the user has to check.
  final bool isCertain;

  const ProposedAmount(this.value, {required this.isCertain});
}

/// The amount [line] states, as a weight of [meal], or null when it states
/// none or nothing says what it weighs.
///
/// Certain only for a stated weight, a stated volume of a food measured in
/// ml, and a spoon or cup the food itself has a weight for. The rest is a
/// starting point: "2 onions" depends on the onion, and 200 ml of flour is
/// not 200 g.
ProposedAmount? proposeAmount(RecipeIngredientLine line, MealEntity meal) {
  final quantity = line.quantity;
  if (quantity == null) return null;
  if (meal.isCountedInServings) {
    // Nothing says what a serving weighs, so a weight or a cup says nothing
    // about how many there are.
    return line.isGrams || line.isMillilitres || line.measure != null
        ? null
        : ProposedAmount(quantity, isCertain: false);
  }
  if (line.isGrams) {
    return ProposedAmount(quantity, isCertain: line.isClear && !meal.isLiquid);
  }
  if (line.isMillilitres) {
    return ProposedAmount(quantity, isCertain: line.isClear && meal.isLiquid);
  }

  final measure = line.measure;
  if (measure != null) {
    final weights = _measureWeights(measure, meal);
    if (weights.isNotEmpty) {
      final lightest = weights.reduce((a, b) => a < b ? a : b);
      final heaviest = weights.reduce((a, b) => a > b ? a : b);
      return ProposedAmount(
        quantity * weights.first,
        // "1 cup, sliced" and "1 cup, mashed" are different amounts.
        isCertain: line.isClear && heaviest <= lightest * 1.1,
      );
    }
    return meal.isLiquid
        ? ProposedAmount(quantity * measure.ml, isCertain: false)
        : null;
  }

  final portions = meal.portions;
  final piece = portions.isNotEmpty
      ? portions[matchPortionToQuery(line.query ?? '', portions) ?? 0]
            .gramWeight
      : meal.scalableServingQuantity;
  return piece == null || piece <= 0
      ? null
      : ProposedAmount(quantity * piece, isCertain: false);
}

/// What one [measure] of [meal] weighs, per portion row that names it.
List<double> _measureWeights(KitchenMeasure measure, MealEntity meal) {
  final weights = <double>[];
  for (final portion in meal.portions) {
    final match = RegExp(
      r'^(\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?)?\s*(\p{L}+)',
      unicode: true,
    ).firstMatch((portion.englishLabel ?? portion.label).trim().toLowerCase());
    if (match == null || !measure.labelWords.contains(match[2])) continue;
    // "0.25 cup" and "2 tbsp" carry the weight of that many.
    final count = match[1] == null
        ? 1.0
        : RecipeIngredientLine._parseNumber(match[1]!);
    if (count != null) weights.add(portion.gramWeight / count);
  }
  return weights;
}
