import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:opennutritracker/core/utils/search_text.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/util/meal_search_match.dart';

/// Scores [meal] against [query] on a 0.0-1.0 scale that is comparable
/// across sources (OFF, Supabase backend, FDC, custom meals, ...). Existing
/// per-source ranking signals (OFF's popularity/relevance fusion, Postgres
/// ts_rank) are dropped by the time results reach [MealEntity] and aren't on
/// a common scale anyway, so this recomputes relevance purely from text
/// overlap between the query and the meal's name/brand, plus small quality
/// tie-breakers.
///
/// Returns 0.0 for an empty query. A meal with no name can still receive a
/// non-zero score when the query matches the brand (weighted at 60% of the
/// equivalent name match).
///
/// A backend record is scored on its title, not on the description it
/// shows (`MealEntity.scoringName`, #1164): "Egg, whole, raw" and "Egg,
/// yolk only, raw" both score as "Egg", the way they did while that was
/// their name. A qualifier the query names joins the title
/// (`MealEntity.scoringQualifiers`): on `whole milk`, "Milk, whole" scores
/// as "Milk whole" — 0.9, the cap — and "Milk, NFS" as "Milk", 0.667, so
/// the record the user asked for is first by score and not by whichever
/// order the list arrived in. Named by the exact token, as every token is
/// matched here; the resolver, and the data source's cut of the backend's
/// rows to the twenty this ranker is handed, name a qualifier by soft
/// prefix instead (`namedQualifiers` in `soft_text_score.dart`), because
/// the two of them must agree with each other, not with this. Everything
/// else has no title apart from its name and is scored as before.
///
/// A name that fits better with the accents left out is scored that way,
/// less [_foldedPenalty] (#576).
double scoreMealRelevance(MealEntity meal, String query) {
  final typed = SearchText(query);
  if (typed.isEmpty) return 0.0;

  final nameScore = _textScore(
    meal.scoringName,
    typed,
    qualifiers: meal.scoringQualifiers,
  );
  final brandScore = _textScore(meal.brands, typed);
  // Brand-only matches (e.g. searching "nestle") still surface the product,
  // but count for less than the same match on the name itself.
  var score = nameScore >= brandScore ? nameScore : brandScore * 0.6;

  // Small, non-decisive tie-breakers so that among near-equal text matches,
  // the more trustworthy/complete result edges ahead.
  if (meal.detailed) score += 0.03;
  // A name in another language than the app's costs more than a machine
  // translation into it, or "Pasta, cooked" would go ahead of the Turkish
  // "Pasta, kremalı" (a cake) in a Turkish app (#1712). It still leaves an
  // exact match above the best inexact one (see [_textScore]).
  if (meal.nameIsForeign) {
    score -= 0.05;
  } else if (meal.machineTranslatedName) {
    score -= 0.03;
  }

  return score.clamp(0.0, 1.0);
}

/// Stable sort of [meals] by [scoreMealRelevance] against [query], highest
/// first. Meals that score equally keep their relative order from [meals]
/// (e.g. the order their own source already ranked them in), so this only
/// reorders across, not within, near-identical relevance tiers.
///
/// Scores are computed once per meal into a parallel (meal, score) record
/// list rather than a `Map<MealEntity, double>` — [MealEntity]'s [Equatable]
/// props are just `[code, name]`, so two distinct entries from different
/// sources (e.g. a not-yet-deduplicated OFF/Supabase pair) can compare equal
/// and would otherwise collide onto the same map key.
///
/// [genericFirst] is [mergeAndRankMeals]'s.
List<MealEntity> rankMealsByRelevance(
  List<MealEntity> meals,
  String query, {
  bool genericFirst = false,
}) {
  final decorated = [
    for (final meal in meals)
      (
        meal: meal,
        score:
            scoreMealRelevance(meal, query) +
            (genericFirst && _isGenericFor(meal, query) ? _genericLift : 0),
      ),
  ];
  mergeSort(decorated, compare: (a, b) => b.score.compareTo(a.score));
  return [for (final entry in decorated) entry.meal];
}

/// Combines the independently-searched OFF ([a]) and Supabase backend ([b])
/// result lists shown by the "All" tab into one list.
///
/// Each input already carries its own local matches (custom meals, recipes,
/// cached/recent history — see `SearchProductsUseCase._buildResult`) ahead
/// of that source's fresh remote results, but since both lists are built
/// independently: (1) the same custom meal or recipe appears in both — the
/// local lookups aren't filtered by source — and (2) the two lists are
/// simply concatenated by the caller, so results are ordered by source
/// first rather than by relevance to [query]. This dedupes across sources,
/// then keeps the user's own content (custom meals, recipes) as a tier
/// above everything else, relevance-sorting within each tier rather than
/// leaving the arbitrary per-source order. Own foods that hold the query as
/// one piece come before those that only hold its words (#1752).
///
/// Beyond exact-key duplicates, the same Open Food Facts product frequently
/// exists as *separate* records (one product, several barcodes) — those
/// have different codes, so the exact-key dedup above doesn't catch them.
/// [_collapseNearDuplicates] handles that within the non-own tier only, and
/// only for OFF products: your own custom meals/recipes are never merged
/// away, even if a remote result happens to share a name (copies of one
/// custom food are the exception, with [dedupeByValues]), and backend
/// (FDC/BLS/...) records are never merged with anything — see the note on
/// [_nearDuplicateKey] for why (#1164).
///
/// [recentlyLogged] holds the [mealSearchKey]s of results the user has
/// logged before (`SearchProductsResult.recentlyLoggedKeys`). Those form a
/// tier of their own, between the user's own content and everything else,
/// relevance-sorted within it (#576): each source's list already puts them
/// above its remote page, and merging used to sort them back into it, so a
/// closer remote match pushed out the food the user logs every day. An OFF
/// product that collapses with a logged one is dropped in favour of the
/// logged copy, whichever scores higher — it is the record the user chose.
/// Two logged copies of one OFF product (two barcodes) collapse to one by
/// the same rule as the rest of the list.
/// A key that matches nothing in [a] or [b] adds nothing. The resolver
/// passes none: it picks its match automatically and stays relevance-only.
///
/// [genericFirst] puts a generic food above the Open Food Facts products
/// that fit [query] about as well, in the last tier only ([_genericLift],
/// #1326). The resolver leaves it off: its sort keeps this order where its
/// own score ties, so it would change what is logged.
///
/// [dedupeByValues] leaves a near-duplicate out only when the one that stays
/// says all it says ([_standsInFor], #576), and does the same for copies of
/// one custom food. Name and brand alone hid other foods: of 15 products
/// they folded away over 15 searches, 14 had other macros. The resolver
/// leaves this off too, as more candidates could change what it picks.
List<MealEntity> mergeAndRankMeals(
  List<MealEntity> a,
  List<MealEntity> b,
  String query, {
  Set<String> recentlyLogged = const {},
  bool genericFirst = false,
  bool dedupeByValues = false,
}) {
  var own = <MealEntity>[];
  final logged = <MealEntity>[];
  final rest = <MealEntity>[];
  for (final meal in _deduplicateAcrossSources([...a, ...b])) {
    final isOwn =
        meal.source == MealSourceEntity.custom ||
        meal.source == MealSourceEntity.recipe;
    if (isOwn) {
      own.add(meal);
    } else if (recentlyLogged.contains(mealSearchKey(meal))) {
      logged.add(meal);
    } else {
      rest.add(meal);
    }
  }
  if (dedupeByValues) {
    own = _collapseNearDuplicates(own, query, byValues: true);
  }
  final collapsedLogged = _collapseNearDuplicates(
    logged,
    query,
    byValues: dedupeByValues,
  );
  final loggedByNearKey = groupBy(collapsedLogged, _nearDuplicateKey);
  bool loggedStandsIn(MealEntity meal) {
    final logged = loggedByNearKey[_nearDuplicateKey(meal)];
    if (logged == null || !dedupeByValues) return logged != null;
    final values = _comparedValues(meal);
    return logged.any((copy) => _standsInFor(_comparedValues(copy), values));
  }

  final collapsedRest = _collapseNearDuplicates(
    [
      for (final meal in rest)
        if (!loggedStandsIn(meal)) meal,
    ],
    query,
    byValues: dedupeByValues,
  );
  return [
    ...rankMealsByRelevance(
      own.where((meal) => mealHasPhrase(meal, query)).toList(),
      query,
    ),
    ...rankMealsByRelevance(
      own.where((meal) => !mealHasPhrase(meal, query)).toList(),
      query,
    ),
    ...rankMealsByRelevance(collapsedLogged, query),
    ...rankMealsByRelevance(collapsedRest, query, genericFirst: genericFirst),
  ];
}

/// What a generic food gains over a product when the list is ranked with
/// `genericFirst` (#1326): just over the two tie-breakers of
/// [scoreMealRelevance] together (0.06). So where the text fits a product
/// called "Brot" and the machine-translated "Brot, weiß" alike, the food
/// goes first, whatever else the two records carry.
///
/// Small enough that a product whose whole name was typed (1.0) stays above
/// a generic food that only comes close (0.9 at most, see [_textScore]).
const _genericLift = 0.07;

/// SR Legacy files brand foods under the brand, in capitals: "KFC, Fried
/// Chicken, …", "POPEYES, …".
final _brandInCapitals = RegExp(r'\p{Lu}{2}', unicode: true);

/// True for a backend record that names every word of [query] and is not
/// itself a brand's. A word it lacks is taken for a brand or a kind, so
/// "Milk chocolate" gains nothing on `milka milk chocolate`.
bool _isGenericFor(MealEntity meal, String query) {
  final title = meal.scoringName;
  if (meal.source != MealSourceEntity.fdc || title == null) return false;
  if (_brandInCapitals.hasMatch(title)) return false;
  final queryTokens = _tokenize(_normalize(query));
  return queryTokens.isNotEmpty &&
      _tokenize(_normalize(meal.name)).containsAll(queryTokens);
}

/// The key a search result is known by across the search stack: its source
/// plus its code, falling back to its name. `SearchProductsUseCase` dedups
/// on it and reports logged results by it ([mergeAndRankMeals]).
String mealSearchKey(MealEntity meal) =>
    '${meal.source.name}:${meal.code ?? meal.name ?? ''}';

/// Same dedup key as `SearchProductsUseCase._deduplicateMeals` (source +
/// code, falling back to name) so a custom meal or recipe that independently
/// surfaced in both the OFF and Food lists collapses to a single entry here.
///
/// With one departure: a backend record without a code is keyed on its
/// identity, not its name. The name fallback would fold two codeless
/// backend siblings that share a description into one entry *here*, before
/// [_collapseNearDuplicates] ever saw them — and that function's rule is
/// that a backend record is never collapsed into anything (#1164). A real
/// backend row always carries its id as its code, so the fallback is never
/// reached for one; keying the codeless case on identity — the same
/// `identityHashCode` [_nearDuplicateKey] already uses for it — is what
/// makes the guarantee exact rather than merely reachable. The same object
/// listed twice still collapses, as it should: one object is one entry.
List<MealEntity> _deduplicateAcrossSources(List<MealEntity> meals) {
  final seenKeys = <String>{};
  final uniqueMeals = <MealEntity>[];
  for (final meal in meals) {
    final key = meal.source == MealSourceEntity.fdc
        ? '${meal.source.name}:${meal.code ?? identityHashCode(meal)}'
        : '${meal.source.name}:${meal.code ?? meal.name ?? ''}';
    if (seenKeys.add(key)) uniqueMeals.add(meal);
  }
  return uniqueMeals;
}

/// Collapses Open Food Facts products that share a normalized name — and,
/// when both sides declare one, the same normalized brand — keeping only
/// the highest [scoreMealRelevance]d entry from each group (ties keep the
/// first-seen one). That score already favors the more complete/trustworthy
/// record (see the `detailed`/`machineTranslatedName` tie-breakers), so
/// "highest score" and "best copy to keep" are the same thing here.
///
/// Matching is exact-normalized-text equality, not edit-distance/fuzzy
/// similarity — deliberately conservative so two distinctly-named foods
/// that merely look alike ("Chicken Breast" vs "Chicken Breast Grilled")
/// are never silently merged. A branded entry only merges with another
/// entry that names the *same* brand; an unbranded entry only merges with
/// another unbranded entry — a bare "Milk" never absorbs a branded
/// "Milk (Horizon)", since those aren't reliably the same product.
///
/// Only OFF products are grouped by name and brand alone. This used to cover every non-own
/// meal, on the theory that the same real-world food shows up as separate
/// records in more than one database, but for the backend's FDC records
/// that theory is wrong: survey records that share a name are *distinct
/// foods*, not copies. 555 `short_title` groups cover 4,215 of the 5,432
/// survey records (the largest holds 140), and while the app showed those
/// records by their short title, "Egg, yolk only, raw" folded into "Egg"
/// beside "Egg, whole, raw" and was gone from the list — the collapse was
/// losing data rather than removing duplicates (#1164). Backend records now
/// keep their full description (see `SpFoodDTO.displayName`), so two of
/// them rarely share a name anyway, but the rule is not "distinct names
/// don't collide" — it is that a backend record is never a duplicate of
/// anything, so each is its own entry regardless of what it is called.
///
/// With [byValues], a group keeps every entry that no other one of it stands
/// in for ([_standsInFor]), each in its own place, and custom foods are
/// grouped as well.
List<MealEntity> _collapseNearDuplicates(
  List<MealEntity> meals,
  String query, {
  required bool byValues,
}) {
  final groups = <String, List<int>>{};
  for (final (index, meal) in meals.indexed) {
    final key = byValues && meal.source == MealSourceEntity.custom
        ? _customFoodKey(meal)
        : _nearDuplicateKey(meal);
    groups.putIfAbsent(key, () => []).add(index);
  }
  final result = List<MealEntity?>.filled(meals.length, null);
  for (final places in groups.values) {
    final ranked = rankMealsByRelevance([
      for (final place in places) meals[place],
    ], query);
    if (!byValues || ranked.length == 1) {
      result[places.first] = ranked.first;
      continue;
    }
    // Read once per meal: every Quick Add named "Lunch" is in one group.
    final kept = Map<MealEntity, List<Object?>>.identity();
    for (final meal in ranked) {
      final values = _comparedValues(meal);
      final gapsCount = meal.source == MealSourceEntity.custom;
      bool standsIn(List<Object?> stays, List<Object?> goes) =>
          _standsInFor(stays, goes, gapsCount: gapsCount);
      if (kept.values.any((other) => standsIn(other, values))) continue;
      kept.removeWhere((_, other) => standsIn(values, other));
      kept[meal] = values;
    }
    for (final place in places) {
      if (kept.containsKey(meals[place])) result[place] = meals[place];
    }
  }
  return result.nonNulls.toList();
}

/// Whether nothing the app knows is lost when the food with the values
/// [stays] is listed and the one with the values [goes] is not, two foods of
/// one name and brand: each nutrient, serving and package figure the second
/// has, the first has too. Both are [_comparedValues].
///
/// A value a product lacks does not keep it in the list. A search hit never
/// has a serving or package size (see `OFFConst`), and with all else equal
/// two of them would be rows nobody could tell apart. In a custom food a gap
/// is what the user entered, so with [gapsCount] it has to match as well.
bool _standsInFor(
  List<Object?> stays,
  List<Object?> goes, {
  bool gapsCount = false,
}) {
  for (var i = 0; i < goes.length; i++) {
    if (goes[i] == stays[i]) continue;
    if (goes[i] != null || gapsCount) return false;
  }
  return true;
}

/// Numbers to two decimals: past that they differ by how they were worked
/// out, not by what the label says.
List<Object?> _comparedValues(MealEntity meal) {
  String? text(String? value) =>
      value == null || value.trim().isEmpty ? null : value.trim();
  return [
    for (final value in [...meal.nutriments.props, meal.servingQuantity])
      (value as double?)?.toStringAsFixed(2),
    text(meal.servingSize),
    text(meal.servingUnit),
    text(meal.mealQuantity),
    text(meal.mealUnit),
    text(meal.localImagePath),
  ];
}

/// Groups custom foods by name and brand; one without a name stays alone.
String _customFoodKey(MealEntity meal) {
  final name = _normalize(meal.name);
  return name.isEmpty
      ? _nearDuplicateKey(meal)
      : '${meal.source.name}|$name|${_normalize(meal.brands)}';
}

String _nearDuplicateKey(MealEntity meal) {
  // Anything that is not an OFF product is keyed on its own identity, so it
  // can only ever be alone in its group. That is the whole of the "FDC
  // records are never collapsed" rule from #1164 — the name-based key below
  // is reserved for the one case it was built for. (source + code is unique
  // here because [_deduplicateAcrossSources] already ran on the same key,
  // identityHashCode fallback included — a codeless backend record is keyed
  // on its identity in both places, as the nameless case below is.)
  if (meal.source != MealSourceEntity.off) {
    return 'single:${meal.source.name}:${meal.code ?? identityHashCode(meal)}';
  }
  final name = _normalize(meal.name);
  // No name to match on — key on identity instead of an empty string, which
  // would otherwise collapse every unrelated nameless meal into one.
  // meal.code is nullable: fall back to identityHashCode so two distinct
  // nameless meals without codes don't share the same key.
  if (name.isEmpty) return 'noname:${meal.source.name}:${meal.code ?? identityHashCode(meal)}';
  final brand = _normalize(meal.brands);
  return brand.isEmpty ? name : '$name|$brand';
}

/// What a match costs that only fits without accents. More than the
/// tie-breakers in [scoreMealRelevance] can add up to, so "Pates" is above
/// "Pâtes" on `pates` whatever else the two records carry, and little enough
/// to leave "Pâtes" at 0.91, over the 0.9 cap in [_formScore] that keeps
/// longer names below a whole one.
const _foldedPenalty = 0.09;

double _textScore(String? text, SearchText query, {String? qualifiers}) {
  final name = SearchText(text);
  final rest = SearchText(qualifiers);
  final score = _formScore(name.written, query.written, rest.written);
  if (!name.hasAccents && !rest.hasAccents && !query.hasAccents) return score;
  final folded = math.max(
    _formScore(name.folded, query.folded, rest.folded),
    _formScore(name.spelledOut, query.spelledOut, rest.spelledOut),
  );
  return math.max(score, folded - _foldedPenalty);
}

/// [qualifiers] is a backend record's text past its title. Only the tokens
/// of it that the query contains are scored — as part of the token overlap,
/// never the contains/prefix bonuses, which read the title as before — so
/// an unnamed qualifier costs nothing and a named one counts for the
/// record that carries it.
double _formScore(
  String normalizedText,
  String normalizedQuery,
  String qualifiers,
) {
  if (normalizedText.isEmpty) return 0.0;
  if (normalizedText == normalizedQuery) return 1.0;

  final queryTokens = _tokenize(normalizedQuery);
  final textTokens = {
    ..._tokenize(normalizedText),
    ..._tokenize(qualifiers).intersection(queryTokens),
  };
  final overlap = _diceCoefficient(textTokens, queryTokens);

  final containsBonus = normalizedText.contains(normalizedQuery) ? 0.2 : 0.0;
  final prefixBonus = normalizedText.startsWith(normalizedQuery) ? 0.15 : 0.0;

  // Capped below 1.0 (not just at it): dice + contains + prefix can sum
  // past 1.0 for a short, close-but-not-exact name (e.g. "Milk & hazelnut"
  // against "milk" hits ~1.02), which used to saturate at the same 1.0
  // ceiling as a real exact match and then tie-break on the meal's
  // original (e.g. OFF popularity) order instead of losing outright. The
  // 0.9 cap leaves enough headroom below the exact-match floor (1.0, or
  // 0.97 with the worst-case machineTranslatedName penalty in
  // [scoreMealRelevance]) that no non-exact match — even boosted by the
  // best-case `detailed` bonus (0.9 + 0.03 = 0.93) — can outrank one.
  return (overlap + containsBonus + prefixBonus).clamp(0.0, 0.9);
}

/// For [_nearDuplicateKey] only. Accents stay in it, however they are stored:
/// it says which products are the same one, and "Pâté" is not "Pâte".
String _normalize(String? text) => text?.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ') ?? '';

Set<String> _tokenize(String normalizedText) =>
    normalizedText.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((token) => token.isNotEmpty).toSet();

/// 2 * |intersection| / (|a| + |b|), the standard token-set similarity
/// measure — cheap to compute and, unlike edit distance, order-independent
/// so "milk chocolate" and "chocolate milk" score identically.
double _diceCoefficient(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return 0.0;
  final intersectionSize = a.intersection(b).length;
  return 2 * intersectionSize / (a.length + b.length);
}
