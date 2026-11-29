import 'dart:convert';

import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/photo_dish.dart';

/// Reads a photograph as a dish: its name, whether it is one food or a
/// cooked dish, and each ingredient with an estimated weight.
///
/// The sibling of `ModelMealPhotoInterpreter`, with the opposite rule about
/// amounts, and on purpose. That path fills rows the user logs one by one,
/// so it takes counts only. This one fills a recipe the user reviews before
/// saving, ingredient by ingredient, with every weight marked as estimated;
/// the estimate is a starting point there rather than a number logged
/// unseen. Nutrition still comes from the food database only.
///
/// Shares [MealItemsApi] with every other read, so every provider and its
/// privacy handling applies unchanged; only the tool and the prompt differ.
class ModelMealDishPhotoInterpreter implements MealDishPhotoInterpreter {
  final MealItemsApi _api;

  ModelMealDishPhotoInterpreter(this._api);

  static const _contentPrompt =
      'Identify the dish in this photo and list its ingredients.';

  static const _systemPrompt = '''
You identify the dish in a photograph of a meal so the user can log it or
save it as a recipe. The app looks every ingredient up in a food database;
you never estimate nutrition.

Rules:
- If the photo shows one food on its own (an apple, a glass of milk, a
  yogurt, a slice of bread), set "kind" to "single" and list that one food.
- Otherwise set "kind" to "dish", give the dish a name in "dishName", and
  list each ingredient you can see or that the dish typically contains.
- Name every ingredient as a generic basic food in the user's language, the
  way a food table names it ("Weizenmehl", "Ei", "Tomate", "Olivenöl",
  "Spaghetti gekocht"). No brands, no amounts in the name.
- For each ingredient, give your best estimate of its weight in grams as
  served on the plate, as a whole number. Cooked foods are weighed cooked.
- Leave out water, salt, pepper and spices that weigh almost nothing.
- Never return calories or any other nutrition value.
- If the photo contains no food, return an empty list.''';

  @override
  Future<PhotoDish> interpret(MealPhoto photo, {String? localeCode}) async {
    final input = await _api.requestToolInput(
      content: MealPhotoContent(
        mediaType: photo.mediaType,
        base64Data: base64Encode(photo.bytes),
        prompt: _contentPrompt,
      ),
      system: localeCode == null
          ? _systemPrompt
          : '$_systemPrompt\nThe user\'s app language is "$localeCode".',
      tool: photoDishTool,
    );
    return photoDishFromJson(input);
  }
}
