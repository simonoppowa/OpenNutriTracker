import 'dart:convert';

import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';

/// A recipe read from another app's file, before any of it is matched to a
/// food. Ingredients are still the text the file carried (#503).
class SchemaOrgRecipe {
  final String name;
  final String? description;

  /// One entry per ingredient of the file. An entry that held something
  /// other than text is kept as an empty string, so the review can show that
  /// an ingredient is there instead of losing it.
  final List<String> ingredients;

  /// The servings the file states, or null when it states none or something
  /// that is not one whole number ("4-6 servings").
  final int? servings;

  /// The yield as written ("24 cookies"), so the user can judge [servings].
  final String? yieldText;

  /// What the file itself says about nutrition, or null without an energy
  /// figure.
  final SourceNutrition? nutrition;

  const SchemaOrgRecipe({
    required this.name,
    required this.description,
    required this.ingredients,
    required this.servings,
    required this.yieldText,
    required this.nutrition,
  });

  /// The same name and ingredients always give the same id. The first import
  /// is stored under it, which is how a second import of the file is
  /// recognised even after the recipe was renamed in the app.
  String get contentId => IdGenerator.getContentID(
    'recipe-file:${jsonEncode([name, ...ingredients])}',
  );

  /// True when [recipe] is this one, imported before, or carries its name.
  bool isSameAs(RecipeEntity recipe) =>
      recipe.id == contentId ||
      recipe.name.trim().toLowerCase() == name.toLowerCase();
}

/// Nutrition of one serving, as the file states it. Grams, except energy.
class SourceNutrition {
  final double kcal;
  final double? carbs;
  final double? fat;
  final double? protein;
  final double? sugars;
  final double? saturatedFat;
  final double? fiber;

  /// The serving's weight, when the file's `servingSize` states one in g or
  /// ml ("1 bowl (350 g)").
  final double? servingWeight;

  const SourceNutrition({
    required this.kcal,
    this.carbs,
    this.fat,
    this.protein,
    this.sugars,
    this.saturatedFat,
    this.fiber,
    this.servingWeight,
  });
}

enum RecipeFileProblemKind {
  fileTooLarge,
  tooManyRecipes,
  notARecipe,
  missingName,
  noIngredients,
  tooManyIngredients,
}

/// Something in the file that could not be used. A kind rather than a
/// message, because the parser has no `BuildContext` to localize with.
class RecipeFileProblem {
  final RecipeFileProblemKind kind;

  /// 1-based position in the file; 0 when the file as a whole is meant.
  final int entry;
  final String? name;

  const RecipeFileProblem(this.kind, {this.entry = 0, this.name});
}

class RecipeFileContent {
  final List<SchemaOrgRecipe> recipes;
  final List<RecipeFileProblem> problems;

  const RecipeFileContent({required this.recipes, required this.problems});
}

/// Reads schema.org `Recipe` JSON (JSON-LD), the format several recipe
/// managers share, and Mealie's own JSON, which uses the same field names
/// without `@type` and with ingredient objects.
///
/// The file is untrusted. Every field may be missing or of any type, nothing
/// in it is fetched, and links and instructions are not read at all. See
/// `docs/recipe-manager-import.md` for the accepted shapes.
class SchemaOrgRecipeParser {
  static const maxFileBytes = 10 * 1024 * 1024;
  static const maxRecipes = 2000;
  static const maxIngredients = 100;

  static const _maxNameLength = 200;
  static const _maxIngredientLength = 300;
  static const _maxDescriptionLength = 2000;

  /// How deep recipes are looked for: a list, inside `@graph`, inside a list.
  static const _maxDepth = 3;

  /// Null when [content] holds no such recipe, or is not JSON. The caller
  /// then reads it as the app's own recipe JSON, which reports its errors.
  static RecipeFileContent? parse(String content) {
    final Object? decoded;
    try {
      decoded = jsonDecode(content.trim());
    } on FormatException {
      return null;
    }

    final entries = <Object?>[];
    _collect(decoded, entries, 0);
    if (!entries.any(_isRecipe)) return null;

    final recipes = <SchemaOrgRecipe>[];
    final problems = <RecipeFileProblem>[];
    // Damaged entries count too: each one is listed as a problem.
    if (entries.where((e) => _isRecipe(e) || !_isTyped(e)).length >
        maxRecipes) {
      return const RecipeFileContent(
        recipes: [],
        problems: [RecipeFileProblem(RecipeFileProblemKind.tooManyRecipes)],
      );
    }

    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (!_isRecipe(entry)) {
        // A page's JSON-LD lists its site and author next to the recipe.
        if (_isTyped(entry)) continue;
        problems.add(
          RecipeFileProblem(RecipeFileProblemKind.notARecipe, entry: i + 1),
        );
        continue;
      }
      _readRecipe(entry as Map, i + 1, recipes, problems);
    }
    return RecipeFileContent(recipes: recipes, problems: problems);
  }

  static void _collect(Object? node, List<Object?> into, int depth) {
    if (depth < _maxDepth) {
      final children = switch (node) {
        List() => node,
        // RecipeSage wraps its export in `recipes`.
        Map() when !_isRecipe(node) => switch (node['@graph'] ??
            node['recipes']) {
          final List list => list,
          _ => null,
        },
        _ => null,
      };
      if (children != null) {
        for (final child in children) {
          _collect(child, into, depth + 1);
        }
        return;
      }
    }
    into.add(node);
  }

  static bool _isTyped(Object? node) => node is Map && node['@type'] != null;

  static bool _isRecipe(Object? node) {
    if (node is! Map) return false;
    final type = node['@type'];
    if (type == null) return node.containsKey('recipeIngredient');
    final types = type is List ? type : [type];
    return types.any(
      (t) => t is String && t.split(RegExp(r'[/:#]')).last == 'Recipe',
    );
  }

  static void _readRecipe(
    Map entry,
    int number,
    List<SchemaOrgRecipe> recipes,
    List<RecipeFileProblem> problems,
  ) {
    final name = _text(entry['name'], _maxNameLength);
    if (name.isEmpty) {
      problems.add(
        RecipeFileProblem(RecipeFileProblemKind.missingName, entry: number),
      );
      return;
    }
    // Mealie before 3.1 could have amounts switched off for a recipe. It goes
    // by this setting, and by the copy beside each ingredient without one.
    final settings = entry['settings'];
    final disableAmount = settings is Map ? settings['disableAmount'] : null;
    final ingredients = _ingredients(
      entry['recipeIngredient'],
      amountsOff: disableAmount is bool ? disableAmount : null,
    );
    if (ingredients.isEmpty || ingredients.length > maxIngredients) {
      problems.add(
        RecipeFileProblem(
          ingredients.isEmpty
              ? RecipeFileProblemKind.noIngredients
              : RecipeFileProblemKind.tooManyIngredients,
          entry: number,
          name: name,
        ),
      );
      return;
    }
    final description = _text(entry['description'], _maxDescriptionLength);
    final (servings, yieldText) = _yield(entry);
    recipes.add(
      SchemaOrgRecipe(
        name: name,
        description: description.isEmpty ? null : description,
        ingredients: List.unmodifiable(ingredients),
        servings: servings,
        yieldText: yieldText,
        nutrition: _nutrition(entry['nutrition']),
      ),
    );
  }

  // --- ingredients ----------------------------------------------------------

  static List<String> _ingredients(Object? raw, {required bool? amountsOff}) {
    final list = switch (raw) {
      String() => _splitText(raw),
      List() => raw,
      Map() when raw['itemListElement'] is List =>
        raw['itemListElement'] as List,
      _ => const [],
    };
    final lines = <String>[];
    for (final item in list) {
      if (item == null) continue;
      if (item is String) {
        final line = _text(item, _maxIngredientLength);
        if (line.isNotEmpty && !_isHeading(line)) lines.add(line);
        continue;
      }
      if (item is Map) {
        final line = _ingredientObject(
          item,
          amountsOff: amountsOff ?? item['disableAmount'] == true,
        );
        if (line != null) lines.add(line);
        continue;
      }
      lines.add('');
    }
    return lines;
  }

  /// One text for all ingredients: a line each, or separated by commas. A
  /// note after a comma then becomes a row of its own, which the user can
  /// leave out. The other way round an ingredient would go missing.
  static List<String> _splitText(String raw) {
    final lines = const LineSplitter()
        .convert(raw)
        .where((line) => line.trim().isNotEmpty)
        .toList();
    if (lines.length != 1) return lines;

    final text = lines.single;
    final parts = <String>[];
    var start = 0;
    // Brackets are matched too, to step over the commas in them.
    for (final match in RegExp(r'\([^()]*\)|[,;]').allMatches(text)) {
      final isDecimal =
          match[0] == ',' &&
          match.start > 0 &&
          _isDigit(text, match.start - 1) &&
          _isDigit(text, match.end);
      if (match[0]!.startsWith('(') || isDecimal) continue;
      parts.add(text.substring(start, match.start));
      start = match.end;
    }
    return parts..add(text.substring(start));
  }

  static bool _isDigit(String text, int index) =>
      index < text.length &&
      text.codeUnitAt(index) >= 0x30 &&
      text.codeUnitAt(index) <= 0x39;

  /// "For the dough:" names a group of ingredients, like a Mealie section
  /// title.
  static bool _isHeading(String line) =>
      RegExp(r'[:：]$').hasMatch(line) && !RegExp(r'\d').hasMatch(line);

  /// The text of an ingredient object, `''` when nothing in it is readable,
  /// or null for a Mealie section title, which is no ingredient.
  static String? _ingredientObject(Map item, {required bool amountsOff}) {
    final ownFood = _nameOf(item['food']);
    // Mealie since 3.5: another recipe as the ingredient, instead of a food.
    final food = ownFood.isNotEmpty
        ? ownFood
        : _nameOf(item['referencedRecipe']);
    final unit = _nameOf(item['unit']);
    final note = _text(item['note'], _maxIngredientLength);
    final quantity = _number(item['quantity']);
    // What Mealie stores when nobody entered an amount. It shows any other
    // quantity even with amounts off.
    final isPlaceholder = amountsOff && quantity == 1;

    if (isPlaceholder && (food.isNotEmpty || unit.isNotEmpty)) {
      // Mealie shows the note alone, so it may be the whole line.
      if (note.isNotEmpty && _names(note, food)) return note;
      return _clip(
        [food, if (note.isNotEmpty) note].join(', '),
        _maxIngredientLength,
      );
    }
    if (food.isNotEmpty || unit.isNotEmpty) {
      // The same text Mealie writes into its own schema.org output. Its
      // `display` field has fractions and rounding for readers instead.
      final main = [
        if (quantity != null && quantity > 0) _formatQuantity(quantity),
        if (unit.isNotEmpty) unit,
        if (food.isNotEmpty) food,
      ].join(' ');
      return _clip(
        [main, if (note.isNotEmpty) note].join(', '),
        _maxIngredientLength,
      );
    }
    if (note.isNotEmpty) {
      // An ingredient Mealie never split: the whole line is the note, and
      // older versions still set the quantity to 1 beside it.
      final stated = RegExp(r'^[\d¼-¾⅐-⅞]').hasMatch(note);
      return isPlaceholder || quantity == null || quantity <= 0 || stated
          ? note
          : _clip('${_formatQuantity(quantity)} $note', _maxIngredientLength);
    }

    // schema.org PropertyValue: {value: "3/4", unitText: "cup", name: "sugar"}
    final propertyName = _text(item['name'], _maxIngredientLength);
    if (propertyName.isNotEmpty && item['value'] != null) {
      final unitText = _text(item['unitText'] ?? item['unitCode'], 40);
      return _clip(
        [
          _text(item['value'], 40),
          if (unitText.isNotEmpty) unitText,
          propertyName,
        ].join(' ').trim(),
        _maxIngredientLength,
      );
    }
    for (final key in ['text', 'display', 'originalText', 'item', 'name']) {
      final line = _text(item[key], _maxIngredientLength);
      if (line.isNotEmpty) return line;
    }
    return _text(item['title'], _maxIngredientLength).isNotEmpty ? null : '';
  }

  /// Whether a word in [note] starts with [food]. True for no food at all.
  static bool _names(String note, String food) => RegExp(
    '(?<!\\p{L})${RegExp.escape(food)}',
    unicode: true,
    caseSensitive: false,
  ).hasMatch(note);

  /// Mealie's units and foods are objects, older versions wrote plain text.
  static String _nameOf(Object? value) =>
      _text(value is Map ? value['name'] : value, 100);

  /// Four decimals, because 0.125 kg cut to 0.13 is 5 g too many.
  static String _formatQuantity(double value) =>
      value.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');

  // --- yield ----------------------------------------------------------------

  static (int?, String?) _yield(Map entry) {
    // Mealie keeps the servings apart from the yield ("1 loaf"). Since 2.3 it
    // always sends them, as 0 when they are not set.
    final stated = entry['recipeServings'];
    final raw = entry['recipeYield'];
    final texts = [
      for (final part in raw is List ? raw : [raw])
        _text(
          part is Map
              ? '${_text(part['value'], 20)} ${_text(part['unitText'], 60)}'
              : part,
          100,
        ),
    ]..removeWhere((t) => t.isEmpty);

    if (stated != null) {
      return (_wholeServings(_number(stated)), texts.firstOrNull);
    }
    if (texts.isEmpty) return (null, null);

    for (final text in texts) {
      final plain = _wholeServings(double.tryParse(text));
      if (plain != null) return (plain, texts.join(', '));
    }
    final numbers = RegExp(
      r'\d+(?:[.,/]\d+)*',
    ).allMatches(texts.join(' ')).toList();
    final only = numbers.length == 1
        ? _wholeServings(double.tryParse(numbers.first[0]!))
        : null;
    return (only, texts.join(', '));
  }

  static int? _wholeServings(double? value) =>
      value != null && value >= 1 && value <= 1000 && value == value.floor()
      ? value.toInt()
      : null;

  // --- nutrition ------------------------------------------------------------

  static SourceNutrition? _nutrition(Object? raw) {
    final map = raw is List ? raw.whereType<Map>().firstOrNull : raw;
    if (map is! Map) return null;
    final kcal = _energy(map['calories']);
    if (kcal == null) return null;
    return SourceNutrition(
      kcal: kcal,
      carbs: _grams(map['carbohydrateContent']),
      fat: _grams(map['fatContent']),
      protein: _grams(map['proteinContent']),
      sugars: _grams(map['sugarContent']),
      saturatedFat: _grams(map['saturatedFatContent']),
      fiber: _grams(map['fiberContent']),
      servingWeight: _servingWeight(map['servingSize']),
    );
  }

  static const _maxEnergy = 20000;

  static final _amount = RegExp(
    r'^(\d+(?:[.,]\d+)*)\s*([^\d\s(/,;]*)',
    unicode: true,
  );

  /// The text of a nutrition figure, `''` when it is not one per serving.
  static String _figure(Object? raw) {
    final text = _text(raw, 60);
    if (RegExp(
      r'(?:per|pro|je|/)\s*100\s*(?:g|ml)',
      caseSensitive: false,
    ).hasMatch(text)) {
      return '';
    }
    // "1 200 kcal" is how French and the SI write 1200.
    return text.replaceFirstMapped(
      RegExp(r'^([1-9]\d{0,2}) (\d{3})(?!\d)'),
      (m) => '${m[1]}${m[2]}',
    );
  }

  static double? _energy(Object? raw) {
    final match = _amount.firstMatch(_figure(raw));
    if (match == null) return null;
    var digits = match[1]!;
    if (raw is! num && RegExp(r'^[1-9]\d{0,2}[.,]\d{3}$').hasMatch(digits)) {
      final asDecimal = double.parse(digits.replaceAll(',', '.'));
      // "119.533 kcal" was calculated by a program, as thousands it would be
      // out of range. "1,200" is 1200. "1.200" is 1200 in German and 1.2 in
      // English, so it is not used.
      if (asDecimal <= _maxEnergy / 1000) {
        if (digits.contains('.')) return null;
        digits = digits.replaceAll(',', '');
      }
    }
    final value = double.tryParse(digits.replaceAll(',', '.'));
    if (value == null || value <= 0) return null;
    final unit = match[2]!.toLowerCase();
    final kcal = switch (unit) {
      _ when unit.startsWith('kj') || unit.startsWith('kilojoule') =>
        UnitCalc.kjToKcal(value),
      '' => value,
      _
          when unit.startsWith('kcal') ||
              unit.startsWith('cal') ||
              unit.startsWith('kilocal') ||
              unit.startsWith('kalor') =>
        value,
      _ => null,
    };
    return kcal == null || kcal > _maxEnergy ? null : kcal;
  }

  static double? _grams(Object? raw) {
    final match = _amount.firstMatch(_figure(raw));
    if (match == null) return null;
    // "1,234 g" may be either; left out rather than guessed.
    if (RegExp(r'^[1-9]\d{0,2},\d{3}$').hasMatch(match[1]!)) return null;
    final value = double.tryParse(match[1]!.replaceAll(',', '.'));
    if (value == null || value > 10000) return null;
    final unit = match[2]!.toLowerCase();
    if (unit.isEmpty || unit == 'g' || unit.startsWith('gram')) return value;
    if (unit == 'mg' || unit.startsWith('milligram')) return value / 1000;
    return null;
  }

  static double? _servingWeight(Object? raw) {
    final match = RegExp(
      r'(\d+(?:[., ]\d+)*)\s*(?:g|ml|gr|grams?|gramm)\b',
      caseSensitive: false,
    ).allMatches(_text(raw, 200)).lastOrNull;
    final digits = match?[1] ?? '';
    // "1,200 g", "1.200 g" and "1 200 g": left for the user to enter.
    if (RegExp(r'(?:^|\D)[1-9]\d{0,2}[., ]\d{3}$').hasMatch(digits)) {
      return null;
    }
    final value = double.tryParse(digits.split(' ').last.replaceAll(',', '.'));
    return value != null && value > 0 && value <= 10000 ? value : null;
  }

  // --- defensive coercion ---------------------------------------------------

  static double? _number(Object? value) {
    final number = switch (value) {
      num() => value.toDouble(),
      String() => double.tryParse(value.trim().replaceAll(',', '.')),
      _ => null,
    };
    return number != null && number.isFinite ? number : null;
  }

  /// Text of another app, made fit to be shown: see [_text].
  static String readText(Object? value, {int max = _maxNameLength}) =>
      _text(value, max);

  /// [value] as one line of at most [max] characters, `''` when it is not
  /// text. A list gives its first element.
  static String _text(Object? value, int max) {
    final raw = value is List && value.isNotEmpty ? value.first : value;
    if (raw is! String && raw is! num) return '';
    return _clip(_decodeEntities(raw.toString()), max);
  }

  /// Text copied from a web page keeps its entities: "1&frac12; cups".
  static String _decodeEntities(String text) => text.replaceAllMapped(
    RegExp(r'&(?:#(\d{1,7})|#[xX]([0-9a-fA-F]{1,6})|([a-zA-Z0-9]{2,8}));'),
    (m) {
      if (m[3] case final name?) return _entities[name] ?? m[0]!;
      final code = m[1] != null
          ? int.parse(m[1]!)
          : int.parse(m[2]!, radix: 16);
      return code <= 0x10ffff ? String.fromCharCode(code) : '';
    },
  );

  static const _entities = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': ' ',
    'ndash': '–',
    'mdash': '—',
    'lsquo': '‘',
    'rsquo': '’',
    'deg': '°',
    'frac12': '½',
    'frac14': '¼',
    'frac34': '¾',
    'auml': 'ä',
    'ouml': 'ö',
    'uuml': 'ü',
    'Auml': 'Ä',
    'Ouml': 'Ö',
    'Uuml': 'Ü',
    'szlig': 'ß',
    'agrave': 'à',
    'eacute': 'é',
    'egrave': 'è',
    'ecirc': 'ê',
    'ccedil': 'ç',
    'ntilde': 'ñ',
  };

  /// Also drops lone surrogates, which JSON can spell and Flutter's text
  /// layout throws on.
  static String _clip(String text, int max) {
    final runes = text
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .runes
        .where((r) => r >= 0x20 && r != 0x7f && (r < 0xd800 || r > 0xdfff))
        .toList();
    if (runes.length <= max) return String.fromCharCodes(runes);
    return '${String.fromCharCodes(runes.take(max - 1)).trimRight()}…';
  }
}
