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

  const RecipeIngredientLine._({
    required this.text,
    required this.query,
    this.quantity,
    this.measure,
    this.isGrams = false,
    this.isMillilitres = false,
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

  /// The second amount of "200 g/7 oz butter".
  static final _secondAmount = RegExp(
    r'^\s*/\s*[\d.,/]+\s*\p{L}+\.?\s',
    unicode: true,
  );

  factory RecipeIngredientLine.parse(String text) {
    var rest = _normalise(text);
    double? quantity;

    final number = _leadingNumber.firstMatch(rest);
    if (number != null) {
      rest = number[3]!;
      final isRange = number[2] != null;
      quantity = isRange ? null : _parseNumber(number[1]!);

      final unit = _leadingUnit.firstMatch(rest);
      final word = unit?[1]!.toLowerCase();
      final ml = word != null && RegExp(r'^fl\.?\s?oz$').hasMatch(word)
          ? UnitCalc.flOzToMl(1)
          : _millilitres[word];
      final grams = _grams[word];
      final measure = _measures[word];
      if (grams != null || ml != null || measure != null) {
        final amount = quantity == null
            ? null
            : _bounded(quantity * (grams ?? ml ?? 1));
        return RecipeIngredientLine._(
          text: text,
          query: _query(
            unit![2]!
                .replaceFirst(_secondAmount, '')
                .trim()
                .replaceFirst(RegExp(r'^of\s+', caseSensitive: false), ''),
          ),
          quantity: amount,
          measure: amount == null ? null : measure,
          isGrams: amount != null && grams != null,
          isMillilitres: amount != null && ml != null,
        );
      }
      if (quantity == null) {
        return RecipeIngredientLine._(text: text, query: _query(rest));
      }
    }

    final query = _query(rest);
    if (query == null) return RecipeIngredientLine._(text: text, query: null);

    // Everything else the app's own reader knows: "Butter 100g", "100克面粉".
    final parsed = parseMealText(
      quantity == null ? query : '${quantity.toStringAsFixed(3)} $query',
    ).items;
    // Its amount was out of bounds. The food is still worth searching for.
    if (parsed.length != 1) {
      return RecipeIngredientLine._(text: text, query: query);
    }
    final item = parsed.single;
    final isOunces = item.unit == 'oz';
    return RecipeIngredientLine._(
      text: text,
      query: item.query,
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

  /// The food in [rest], without the preparation after a comma ("flour,
  /// sifted"). Null when no letter is left to search for.
  static String? _query(String rest) {
    for (final part in rest.split(_separator)) {
      if (_letter.hasMatch(part)) return part.trim();
    }
    return null;
  }
}

/// What an ingredient line comes to on one particular food.
class ProposedAmount {
  /// In grams, or ml for a food measured in ml.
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
  if (line.isGrams) {
    return ProposedAmount(quantity, isCertain: !meal.isLiquid);
  }
  if (line.isMillilitres) {
    return ProposedAmount(quantity, isCertain: meal.isLiquid);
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
        isCertain: heaviest <= lightest * 1.1,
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
