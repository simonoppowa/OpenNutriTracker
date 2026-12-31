import 'package:opennutritracker/core/utils/search_text.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/util/name_word_match.dart';
import 'package:opennutritracker/features/add_meal/util/soft_text_score.dart';

/// Anything that is not part of a word. Combining marks are, so a letter
/// stored as "a" plus an umlaut dots mark does not end its word.
final _separators = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

/// Whether the name or the brand of [meal] holds [query] as one piece,
/// whatever the case, the accents and the number of spaces. False for a
/// blank query.
bool mealHasPhrase(MealEntity meal, String query) =>
    _phraseFit(meal, SearchText(query)).found;

/// The [meals] whose name or brand holds [query] as one piece, those that
/// hold it with the accents as typed first, else in the order they came in.
List<MealEntity> mealsWithPhrase(Iterable<MealEntity> meals, String query) {
  final typed = SearchText(query);
  return exactFirst(meals, (meal) => _phraseFit(meal, typed));
}

SearchFit _phraseFit(MealEntity meal, SearchText query) => SearchText(
  meal.name,
).contains(query).or(SearchText(meal.brands).contains(query));

/// Whether [meal] may be logged for [query] without the user reading it: it
/// holds the query as one piece with the accents as typed, or as whole words
/// without them.
///
/// One loose end is enough there. "creme fraiche" may become their "Crème
/// fraîche", and "Apfel" their "Apfelkuchen" as it always could, but "Äpfel"
/// may not: the database has apples.
bool mealFitsUnread(MealEntity meal, String query) {
  final typed = SearchText(query);
  if (_phraseFit(meal, typed) == SearchFit.exact) return true;
  return SearchText(meal.name).fit(typed, _hasWordRun).found ||
      SearchText(meal.brands).fit(typed, _hasWordRun).found;
}

bool _hasWordRun(String text, String query) {
  final words = _words(query);
  return words.isNotEmpty &&
      ' ${_words(text).join(' ')} '.contains(' ${words.join(' ')} ');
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
///
/// A word may also differ from one of the name in its ending ([wordsAgree]):
/// "pancakes" finds "Pancake". That is the weakest fit, listed last.
bool mealMatchesSearch(MealEntity meal, String query) =>
    mealsMatchingSearch([meal], query).isNotEmpty;

/// The [meals] a search for [query] finds ([mealMatchesSearch]): those that
/// fit with the accents as typed, then those that only fit without them,
/// each in the order they came in.
List<MealEntity> mealsMatchingSearch(Iterable<MealEntity> meals, String query) {
  final typed = SearchText(query);
  final words = [for (final word in _words(typed.written)) SearchText(word)];
  // One word on its own is one piece: nothing more to find by its words.
  final oneWord = words.length == 1 && words.single.written == typed.written;
  return exactFirst(meals, (meal) {
    final name = SearchText(meal.name);
    final brand = SearchText(meal.brands);
    final phrase = name.contains(typed).or(brand.contains(typed));
    if (phrase == SearchFit.exact || words.isEmpty) return phrase;
    if (oneWord && phrase.found) return phrase;
    final text = name.followedBy(brand);
    var fit = SearchFit.exact;
    for (final word in words) {
      final found = _wordFit(text, word);
      if (!found.found && !_agreesInAWord(name, word)) return phrase;
      if (found != SearchFit.exact) fit = SearchFit.folded;
    }
    return fit;
  });
}

/// Whether [word] is a word of [name] up to its ending. Not for scripts
/// written without spaces, where a "word" is the whole name.
bool _agreesInAWord(SearchText name, SearchText word) =>
    !isUnspaced(word.written) &&
    name
        .fit(word, (name, word) => _words(name).any((t) => wordsAgree(word, t)))
        .found;

/// How [text] holds [word], by the length it was typed in: "öl" is two
/// letters even where it is compared as "oel".
SearchFit _wordFit(SearchText text, SearchText word) =>
    word.written.length > 2 || isUnspaced(word.written)
    ? text.contains(word)
    : text.fit(
        word,
        (text, word) =>
            _words(text).any((textWord) => textWord.startsWith(word)),
      );

List<String> _words(String text) =>
    text.split(_separators).where((word) => word.isNotEmpty).toList();
