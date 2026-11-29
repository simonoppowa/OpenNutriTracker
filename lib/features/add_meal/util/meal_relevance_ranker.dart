import 'package:collection/collection.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';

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
double scoreMealRelevance(MealEntity meal, String query) {
  final normalizedQuery = _normalize(query);
  if (normalizedQuery.isEmpty) return 0.0;

  final nameScore = _textScore(
    meal.scoringName,
    normalizedQuery,
    qualifiers: meal.scoringQualifiers,
  );
  final brandScore = _textScore(meal.brands, normalizedQuery);
  // Brand-only matches (e.g. searching "nestle") still surface the product,
  // but count for less than the same match on the name itself.
  var score = nameScore >= brandScore ? nameScore : brandScore * 0.6;

  // Small, non-decisive tie-breakers so that among near-equal text matches,
  // the more trustworthy/complete result edges ahead.
  if (meal.detailed) score += 0.03;
  if (meal.machineTranslatedName) score -= 0.03;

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
List<MealEntity> rankMealsByRelevance(List<MealEntity> meals, String query) {
  final decorated = [for (final meal in meals) (meal: meal, score: scoreMealRelevance(meal, query))];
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
/// leaving the arbitrary per-source order.
///
/// Beyond exact-key duplicates, the same Open Food Facts product frequently
/// exists as *separate* records (one product, several barcodes) — those
/// have different codes, so the exact-key dedup above doesn't catch them.
/// [_collapseNearDuplicates] handles that within the non-own tier only, and
/// only for OFF products: your own custom meals/recipes are never merged
/// away, even if a remote result happens to share a name, and backend
/// (FDC/BLS/...) records are never merged with anything — see the note on
/// [_nearDuplicateKey] for why (#1164).
///
/// [referenceFirst] adds a tier for the search screen: reference foods
/// (the backend's BLS/FDC records) rank above every Open Food Facts
/// product, so a basic food such as "Mehl" or "Milch" is not buried under
/// branded products that happen to score as well on text. The screen only
/// asks for it when [referenceFoodsLead] says the reference foods answer
/// the query; the AI resolver keeps the single merged tier it was tuned on.
List<MealEntity> mergeAndRankMeals(
  List<MealEntity> a,
  List<MealEntity> b,
  String query, {
  bool referenceFirst = false,
}) {
  final own = <MealEntity>[];
  final rest = <MealEntity>[];
  for (final meal in _deduplicateAcrossSources([...a, ...b])) {
    final isOwn = meal.source == MealSourceEntity.custom || meal.source == MealSourceEntity.recipe;
    (isOwn ? own : rest).add(meal);
  }
  final collapsedRest = _collapseNearDuplicates(_dropBackendCopiesOfBasicFoods(rest), query);
  if (!referenceFirst) {
    return [...rankMealsByRelevance(own, query), ...rankMealsByRelevance(collapsedRest, query)];
  }
  final reference = [
    for (final meal in collapsedRest)
      if (meal.source == MealSourceEntity.fdc) meal,
  ];
  final products = [
    for (final meal in collapsedRest)
      if (meal.source != MealSourceEntity.fdc) meal,
  ];
  return [
    ...rankMealsByRelevance(own, query),
    ..._rankReferenceFoods(reference, query),
    ...rankMealsByRelevance(products, query),
  ];
}

/// True when the backend's reference foods answer [query] well enough to
/// lead the search list ahead of Open Food Facts: at least one of them
/// carries every query token in its name, as a word or inside a compound
/// ("milch" in "Vollmilch"), allowing a plural ending ("tomaten" finds
/// "Tomate"). A query naming a brand ("Milka", "Barilla Spaghetti") has a
/// token no reference food carries, so it keeps the old merged ranking and
/// the screen waits for Open Food Facts as before.
bool referenceFoodsLead(List<MealEntity> foods, String query) {
  final tokens = _tokenize(_normalize(query));
  if (tokens.isEmpty) return false;
  for (final meal in foods) {
    if (meal.source != MealSourceEntity.fdc) continue;
    final name = _normalize(meal.name);
    if (name.isEmpty) continue;
    if (tokens.every((token) => _nameCarries(name, token))) return true;
  }
  return false;
}

bool _nameCarries(String normalizedName, String token) {
  if (normalizedName.contains(token)) return true;
  final stem = _pluralStem(token);
  return stem != null && normalizedName.contains(stem);
}

/// [token] without a German or English plural ending, or null when there
/// is none or what is left is too short to match on safely ("eier" stays
/// as it is rather than becoming "ei", which "Weizen" and "Reis" contain).
String? _pluralStem(String token) {
  for (final ending in const ['en', 'er', 'es', 'n', 's', 'e']) {
    if (token.endsWith(ending)) {
      final stem = token.substring(0, token.length - ending.length);
      return stem.length >= 3 ? stem : null;
    }
  }
  return null;
}

/// The bundled basic foods first, in the order they arrived in, then the
/// other reference foods by relevance with BLS records ahead of the other
/// datasets among equals, so the entry a German user expects ("Weizenmehl
/// Type 405" from the BLS) edges ahead of a USDA record that scores the
/// same.
///
/// The basic foods are not re-scored: `BasicFoodCatalogue` already ranked
/// them on the words people type for them, which the name alone does not
/// carry. On `eier` the name-only score put "Eierteigwaren" (egg pasta)
/// above "Hühnerei" (egg), whose name does not contain the word at all.
List<MealEntity> _rankReferenceFoods(List<MealEntity> meals, String query) {
  final basics = [
    for (final meal in meals)
      if (meal.isBasicFood) meal,
  ];
  final decorated = [
    for (final meal in meals)
      if (!meal.isBasicFood)
        (
          meal: meal,
          score:
              scoreMealRelevance(meal, query) +
              (meal.backendSource == SPConst.blsSourceCode ? 0.02 : 0.0),
        ),
  ];
  mergeSort(decorated, compare: (a, b) => b.score.compareTo(a.score));
  return [...basics, for (final entry in decorated) entry.meal];
}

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

/// A bundled basic food is a BLS record, and the backend serves the same
/// record again once it answers, under its own id. The two cannot be
/// matched by code (the bundle comes from the BLS file, not the backend),
/// so a backend BLS record whose name equals a basic food's is dropped and
/// the basic food, already on screen, stays. Only that pair is folded:
/// two backend records are never merged with each other (#1164).
List<MealEntity> _dropBackendCopiesOfBasicFoods(List<MealEntity> meals) {
  final basicNames = {
    for (final meal in meals)
      if (meal.isBasicFood) _normalize(meal.name),
  };
  if (basicNames.isEmpty) return meals;
  return [
    for (final meal in meals)
      if (meal.isBasicFood ||
          meal.backendSource != SPConst.blsSourceCode ||
          !basicNames.contains(_normalize(meal.name)))
        meal,
  ];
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
/// Only OFF products are grouped at all. This used to cover every non-own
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
List<MealEntity> _collapseNearDuplicates(List<MealEntity> meals, String query) {
  final groupOrder = <String>[];
  final groups = <String, List<MealEntity>>{};
  for (final meal in meals) {
    final key = _nearDuplicateKey(meal);
    if (!groups.containsKey(key)) groupOrder.add(key);
    groups.putIfAbsent(key, () => []).add(meal);
  }
  return [for (final key in groupOrder) _highestScoring(groups[key]!, query)];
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

MealEntity _highestScoring(List<MealEntity> group, String query) {
  var best = group.first;
  var bestScore = scoreMealRelevance(best, query);
  for (final meal in group.skip(1)) {
    final score = scoreMealRelevance(meal, query);
    if (score > bestScore) {
      best = meal;
      bestScore = score;
    }
  }
  return best;
}

/// [qualifiers] is a backend record's text past its title. Only the tokens
/// of it that the query contains are scored — as part of the token overlap,
/// never the contains/prefix bonuses, which read the title as before — so
/// an unnamed qualifier costs nothing and a named one counts for the
/// record that carries it.
double _textScore(
  String? text,
  String normalizedQuery, {
  String? qualifiers,
}) {
  final normalizedText = _normalize(text);
  if (normalizedText.isEmpty) return 0.0;
  if (normalizedText == normalizedQuery) return 1.0;

  final queryTokens = _tokenize(normalizedQuery);
  final textTokens = {
    ..._tokenize(normalizedText),
    ..._tokenize(_normalize(qualifiers)).intersection(queryTokens),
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
