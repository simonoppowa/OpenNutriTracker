import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_photo_interpreter.dart';

export 'package:opennutritracker/features/add_meal/domain/meal_photo_interpreter.dart'
    show MealPhoto;

/// What a photograph shows: one food on its own, or a cooked dish made of
/// several.
enum PhotoDishKind { single, dish }

/// One ingredient a model saw, with its **estimate** of the weight.
///
/// This is the one place the app lets a model say a number of grams, and the
/// difference from the counted-photo path (`ModelMealPhotoInterpreter`) is
/// deliberate and bounded: the grams are a starting value the user is shown
/// as an estimate and confirms or changes before anything is saved. The
/// nutrition still comes from the food database, never from the model.
class PhotoDishIngredient {
  /// The food name alone, in the user's language, for the food search.
  final String query;

  /// Estimated weight as served. Null when the model gave none or one this
  /// app will not believe (see [photoDishFromJson]); the user enters it.
  final double? grams;

  const PhotoDishIngredient({required this.query, this.grams});

  @override
  String toString() => 'PhotoDishIngredient($query, $grams)';
}

/// What [MealDishPhotoInterpreter] read from a photograph.
class PhotoDish {
  /// The dish's name, e.g. "Spaghetti Bolognese". Null for a reply without
  /// one; the user names the recipe then.
  final String? name;

  final PhotoDishKind kind;
  final List<PhotoDishIngredient> ingredients;

  const PhotoDish({
    required this.name,
    required this.kind,
    required this.ingredients,
  });

  /// The model looked and saw no food.
  bool get isEmpty => ingredients.isEmpty;
}

/// Reads a photograph of a meal as a dish to cook again or log: its name,
/// whether it is one food or several, and each ingredient with an estimated
/// weight.
///
/// **An implementation may not produce nutrition values.** Weights are
/// estimates and are marked as such wherever they are shown.
abstract interface class MealDishPhotoInterpreter {
  /// Raises [MealInterpreterException] for every ordinary failure.
  Future<PhotoDish> interpret(MealPhoto photo, {String? localeCode});
}

const photoDishToolName = 'record_dish';

/// The schema of the dish tool. **No nutrition fields, by construction**,
/// the same promise [mealItemsToolSchema] makes. `grams` is an estimate of
/// weight as served, and [photoDishFromJson] bounds it in Dart.
const photoDishToolSchema = {
  'type': 'object',
  'properties': {
    'dishName': {
      'type': 'string',
      'description':
          'The name of the dish, in the user\'s language, as a person would '
          'name it ("Spaghetti Bolognese", "Rührei mit Toast").',
    },
    'kind': {
      'type': 'string',
      'enum': ['single', 'dish'],
      'description':
          '"single" for one food on its own (an apple, a glass of milk, a '
          'yogurt), "dish" for anything made of several ingredients.',
    },
    'items': {
      'type': 'array',
      'items': {
        'type': 'object',
        'properties': {
          'query': {
            'type': 'string',
            'description':
                'A generic basic food, in the user\'s language, no amount, '
                'no brand: "Weizenmehl", "Ei", "Tomate", "Olivenöl".',
          },
          'grams': {
            'type': 'number',
            'description':
                'Your best estimate of this ingredient\'s weight in grams as '
                'served on the plate. A whole number.',
          },
        },
        'required': ['query'],
        'additionalProperties': false,
      },
    },
  },
  'required': ['kind', 'items'],
  'additionalProperties': false,
};

const photoDishTool = MealTool(
  name: photoDishToolName,
  description: 'Record the dish in the photo and its ingredients.',
  schema: photoDishToolSchema,
);

/// Bounds on what a model may estimate. A plate rarely carries more than
/// about a kilo of food; these leave room for a large serving and refuse
/// the kind of number only a misread produces.
const photoDishMaxIngredients = 25;
const photoDishMinGrams = 1.0;
const photoDishMaxGramsPerIngredient = 2000.0;
const photoDishMaxGramsTotal = 3000.0;
const photoDishMaxQueryLength = 80;

/// Reads the dish tool's input, enforcing in Dart what the schema only asks.
///
/// - Fields the schema does not name are ignored, so a `calories` the model
///   added never gets anywhere.
/// - An item without a usable `query` is dropped; one with grams outside
///   [photoDishMinGrams]–[photoDishMaxGramsPerIngredient] keeps its name and
///   loses the number, so the user enters it.
/// - When the estimates add up to more than [photoDishMaxGramsTotal], none
///   of them is believed.
/// - At most [photoDishMaxIngredients] items are kept.
/// - A missing or unknown `kind` is read from the items: one item is a
///   single food, more are a dish.
///
/// Raises, as [mealItemsFromJson] does, when `items` is missing or every
/// entry in it was dropped: that is a reply other than the one asked for,
/// not a photo without food.
PhotoDish photoDishFromJson(Map<dynamic, dynamic> input) {
  final rawItems = input['items'];
  if (rawItems is! List) {
    throw const MealInterpreterException('tool call has no items');
  }

  final ingredients = <PhotoDishIngredient>[];
  for (final raw in rawItems) {
    if (ingredients.length >= photoDishMaxIngredients) break;
    if (raw is! Map) continue;
    final query = raw['query'];
    if (query is! String) continue;
    final trimmed = query.trim();
    if (trimmed.isEmpty || trimmed.length > photoDishMaxQueryLength) continue;
    ingredients.add(
      PhotoDishIngredient(query: trimmed, grams: _gramsFrom(raw['grams'])),
    );
  }
  if (ingredients.isEmpty && rawItems.isNotEmpty) {
    throw const MealInterpreterException('every item in the tool call dropped');
  }

  final total = ingredients.fold<double>(0, (sum, i) => sum + (i.grams ?? 0));
  final believable = total <= photoDishMaxGramsTotal;

  final rawName = input['dishName'];
  final name = rawName is String && rawName.trim().isNotEmpty
      ? rawName.trim()
      : null;

  return PhotoDish(
    name: name != null && name.length <= photoDishMaxQueryLength ? name : null,
    kind: switch (input['kind']) {
      'single' => PhotoDishKind.single,
      'dish' => PhotoDishKind.dish,
      _ => ingredients.length <= 1 ? PhotoDishKind.single : PhotoDishKind.dish,
    },
    ingredients: [
      for (final ingredient in ingredients)
        believable ? ingredient : PhotoDishIngredient(query: ingredient.query),
    ],
  );
}

/// Grams within bounds, rounded to whole grams; null otherwise. A string is
/// accepted the way [mealItemsFromJson] accepts one.
double? _gramsFrom(Object? raw) {
  final value = switch (raw) {
    num n => n.toDouble(),
    String s => double.tryParse(s.replaceAll(',', '.')),
    _ => null,
  };
  if (value == null || !value.isFinite) return null;
  if (value < photoDishMinGrams || value > photoDishMaxGramsPerIngredient) {
    return null;
  }
  return value.roundToDouble();
}
