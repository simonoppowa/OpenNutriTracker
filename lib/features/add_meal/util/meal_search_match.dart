import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/util/soft_text_score.dart';

/// Anything that is not part of a word. Combining marks are, so a letter
/// stored as "a" plus an umlaut dots mark does not end its word.
final _separators = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

String _normalize(String? text) =>
    text?.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ') ?? '';

/// Whether the name or the brand of [meal] holds [query] as one piece,
/// whatever the case and the number of spaces. False for a blank query.
bool mealHasPhrase(MealEntity meal, String query) {
  final phrase = _normalize(query);
  return phrase.isNotEmpty &&
      (_normalize(meal.name).contains(phrase) ||
          _normalize(meal.brands).contains(phrase));
}

/// Whether a search for [query] finds [meal], one of the user's own foods:
/// it holds the query as one piece ([mealHasPhrase]), or every word of the
/// query stands somewhere in its name or brand, in any order. "Nudeln
/// Tomate" finds "Nudeln mit Tomate" (#1752).
///
/// A word may stand inside a longer one ("Soße" in "Tomatensoße"), but one
/// of one or two letters has to start a word, or "Milch Ei" would find
/// "Milchreis". Scripts written without spaces have no word starts to
/// compare, so there it may stand anywhere.
bool mealMatchesSearch(MealEntity meal, String query) {
  if (mealHasPhrase(meal, query)) return true;
  final words = _words(query);
  if (words.isEmpty) return false;
  final text = _normalize('${meal.name ?? ''} ${meal.brands ?? ''}');
  final textWords = _words(text);
  return words.every(
    (word) => word.length > 2 || isWrittenWithoutSpaces(word)
        ? text.contains(word)
        : textWords.any((textWord) => textWord.startsWith(word)),
  );
}

List<String> _words(String text) => _normalize(
  text,
).split(_separators).where((word) => word.isNotEmpty).toList();
