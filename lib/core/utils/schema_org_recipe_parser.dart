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
    if (entries.where(_isRecipe).length > maxRecipes) {
      return const RecipeFileContent(
        recipes: [],
        problems: [RecipeFileProblem(RecipeFileProblemKind.tooManyRecipes)],
      );
    }

    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (!_isRecipe(entry)) {
        // A page's JSON-LD lists its site and author next to the recipe.
        if (entry is Map && entry['@type'] != null) continue;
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
    final ingredients = _ingredients(entry['recipeIngredient']);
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

  static List<String> _ingredients(Object? raw) {
    final list = switch (raw) {
      // Some tools write one text with a line per ingredient.
      String() => const LineSplitter().convert(raw),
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
        if (line.isNotEmpty) lines.add(line);
        continue;
      }
      if (item is Map) {
        final line = _ingredientObject(item);
        if (line != null) lines.add(line);
        continue;
      }
      lines.add('');
    }
    return lines;
  }

  /// The text of an ingredient object, `''` when nothing in it is readable,
  /// or null for a Mealie section title, which is no ingredient.
  static String? _ingredientObject(Map item) {
    final food = _nameOf(item['food']);
    final unit = _nameOf(item['unit']);
    final note = _text(item['note'], _maxIngredientLength);
    final quantity = _number(item['quantity']);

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
      final stated = RegExp(r'^[\d½⅓⅔¼¾⅛]').hasMatch(note);
      return quantity == null || quantity <= 0 || stated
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

  /// Mealie's units and foods are objects, older versions wrote plain text.
  static String _nameOf(Object? value) =>
      _text(value is Map ? value['name'] : value, 100);

  static String _formatQuantity(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);

  // --- yield ----------------------------------------------------------------

  static (int?, String?) _yield(Map entry) {
    // Mealie keeps the servings apart from the yield ("1 loaf").
    final mealie = _wholeServings(_number(entry['recipeServings']));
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

    if (mealie != null) return (mealie, texts.firstOrNull);
    if (texts.isEmpty) return (null, null);

    for (final text in texts) {
      final plain = _wholeServings(double.tryParse(text));
      if (plain != null) return (plain, texts.join(', '));
    }
    final numbers = RegExp(r'\d+(?:[.,/]\d+)*').allMatches(texts.first);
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

  static final _amount = RegExp(
    r'^(\d+(?:[.,]\d+)*)\s*([^\d\s(/,;]*)',
    unicode: true,
  );

  static double? _energy(Object? raw) {
    final match = _amount.firstMatch(_text(raw, 60));
    if (match == null) return null;
    var digits = match[1]!;
    // Three digits after a comma are thousands: no one states calories to a
    // thousandth.
    if (RegExp(r'^\d{1,3}(?:,\d{3})+$').hasMatch(digits)) {
      digits = digits.replaceAll(',', '');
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
    return kcal == null || kcal > 20000 ? null : kcal;
  }

  static double? _grams(Object? raw) {
    final match = _amount.firstMatch(_text(raw, 60));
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
      r'(\d+(?:[.,]\d+)?)\s*(?:g|ml|gr|grams?|gramm)\b',
      caseSensitive: false,
    ).allMatches(_text(raw, 200)).lastOrNull;
    final value = double.tryParse(match?[1]!.replaceAll(',', '.') ?? '');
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

  /// [value] as one line of at most [max] characters, `''` when it is not
  /// text. A list gives its first element.
  static String _text(Object? value, int max) {
    final raw = value is List && value.isNotEmpty ? value.first : value;
    if (raw is! String && raw is! num) return '';
    return _clip(raw.toString(), max);
  }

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
