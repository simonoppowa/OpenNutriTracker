import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/photo_dish.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

/// One ingredient from the photo and the food it was matched to.
class PhotoDishMatch {
  final PhotoDishIngredient ingredient;

  /// The food whose nutrition the ingredient takes. Null when nothing in
  /// the databases matched with an energy value; the user adds it by hand.
  final MealEntity? meal;

  const PhotoDishMatch({required this.ingredient, required this.meal});
}

/// A photo read as a dish, with every ingredient matched to a food: what the
/// add screen turns into a recipe to review, or a single food to log.
class PhotoDishDraft {
  final String? name;
  final PhotoDishKind kind;
  final List<PhotoDishMatch> matches;

  const PhotoDishDraft({
    required this.name,
    required this.kind,
    required this.matches,
  });

  List<PhotoDishMatch> get matched =>
      matches.where((m) => m.meal != null).toList();

  /// Ingredients nothing matched, by the name the model gave them.
  List<String> get unmatched => [
    for (final m in matches)
      if (m.meal == null) m.ingredient.query,
  ];
}

/// Matches each ingredient of a [PhotoDish] to a food.
///
/// The bundled basic foods come first: the model is asked for generic names
/// ("Ei", "Weizenmehl"), which is exactly what that list holds, and it
/// answers offline. Anything it does not hold goes through the same
/// resolver the typed and counted-photo paths use.
///
/// Only a food with an energy value is taken. Open Food Facts text-search
/// hits carry no nutriments any more, and one of those as an ingredient
/// would count as nothing in the recipe.
class ResolvePhotoDishUseCase {
  final ResolveParsedMealsUseCase _resolver;

  /// The bundled basic foods matching a query, in the user's language.
  final Future<List<MealEntity>> Function(String query, String? languageCode)
  _basicFoods;

  ResolvePhotoDishUseCase(this._resolver, this._basicFoods);

  Future<PhotoDishDraft> resolve(PhotoDish dish, {String? localeCode}) async {
    final matches = await Future.wait(
      dish.ingredients.map((ingredient) => _match(ingredient, localeCode)),
    );
    return PhotoDishDraft(name: dish.name, kind: dish.kind, matches: matches);
  }

  Future<PhotoDishMatch> _match(
    PhotoDishIngredient ingredient,
    String? localeCode,
  ) async {
    final basics = await _basicFoods(ingredient.query, localeCode);
    if (basics.isNotEmpty) {
      return PhotoDishMatch(ingredient: ingredient, meal: basics.first);
    }
    final resolved = await _resolver.resolve([
      ParsedMealItem(
        query: ingredient.query,
        quantity: ingredient.grams,
        unit: ingredient.grams == null ? null : 'g',
      ),
    ]);
    final usable = resolved.single.candidates.where(
      (meal) => meal.nutriments.energyKcal100 != null,
    );
    return PhotoDishMatch(
      ingredient: ingredient,
      meal: usable.isEmpty ? null : usable.first,
    );
  }
}
