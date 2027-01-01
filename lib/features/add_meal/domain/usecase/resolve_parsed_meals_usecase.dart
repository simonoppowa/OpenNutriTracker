import 'dart:async';
import 'dart:math' as math;

import 'package:logging/logging.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/meal_relevance_ranker.dart';
import 'package:opennutritracker/features/add_meal/util/meal_search_match.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/add_meal/util/portion_unit.dart';
import 'package:opennutritracker/features/add_meal/util/resolver_relevance.dart';

/// Below this the top candidate is a guess rather than an answer, and the
/// review screen (#602) should say so instead of presenting it as settled.
///
/// The value is a judgement, not a measurement: it sits above what an
/// unrelated long product name scores on a short query (`eggs` → `Cadbury
/// Creme Eggs Multipack 5 Pack` is 0.29) and below what a
/// same-word-different-inflection match scores against a one-word name
/// (`eggs` → `Egg` is 0.75).
///
/// It was set while backend records were shown by their short title, and
/// #1164 changed what they show to the full description without moving
/// it. That did not move the scores either: a backend record is still
/// scored on its title (`MealEntity.scoringName`), so `eggs` → "Egg,
/// whole, raw" is the `eggs` → `Egg` match above, 0.75, and clears the
/// floor as it always did. Scored on the description it would be 0.375 —
/// every token past the one that matched costs — and the #601 case this
/// scorer exists for would have been flagged as a guess.
const kResolutionConfidenceFloor = 0.45;

/// One parsed item and what the food search made of it.
///
/// [candidates] is ranked best-first and may be empty — an item the search
/// could not resolve is returned unresolved rather than dropped, so the
/// review screen can show it and let the user fix or skip it. A silent drop
/// is the one failure mode that loses data without telling anyone.
class ResolvedMealItem {
  final ParsedMealItem parsed;
  final List<MealEntity> candidates;
  final int selectedIndex;

  /// Score of the selected candidate, 0.0-1.0. Zero when unresolved.
  final double confidence;

  /// True when a food source could not be asked, so an empty [candidates]
  /// says nothing about whether the food exists there.
  final bool searchFailed;

  const ResolvedMealItem({
    required this.parsed,
    required this.candidates,
    required this.selectedIndex,
    required this.confidence,
    this.searchFailed = false,
  });

  bool get isResolved => candidates.isNotEmpty;

  /// Every source answered and none has the food. The one case a model may
  /// estimate (#1640).
  ///
  /// Not a weak match: that row holds a database food the user can check or
  /// change, and [isLowConfidence] already says so. Not a failed search
  /// either, or being offline would turn known foods into estimates.
  bool get isMiss => candidates.isEmpty && !searchFailed;

  MealEntity? get selected => isResolved ? candidates[selectedIndex] : null;

  /// True when a match was found but is weak enough that the review screen
  /// should flag it rather than presenting it as settled.
  bool get isLowConfidence =>
      isResolved && confidence < kResolutionConfidenceFloor;

  @override
  String toString() =>
      'ResolvedMealItem(query: ${parsed.query}, candidates: ${candidates.length}, '
      'confidence: ${confidence.toStringAsFixed(2)})';
}

/// Turns the parser's search intents into real food-database entries,
/// reusing the existing search stack rather than adding a new one.
///
/// Both tiers of #599 converge here: the parser and the model emit the same
/// `(query, quantity, unit)` and never a nutrient value, so every number this
/// class returns comes from a food source. It only says when there is none,
/// through [ResolvedMealItem.isMiss]; asking a model for an estimate then is
/// `EstimateMissedMealsUseCase` (#1640).
class ResolveParsedMealsUseCase {
  /// How many thin Open Food Facts hits one counted item may look up in
  /// full — see [_withFullOffRecords]. Enough to get past a few products
  /// that tie on the name and carry no serving; few enough that a
  /// two-item meal costs about as many product reads as tapping + on a
  /// handful of search results.
  static const _maxOffLookups = 5;

  /// How long one full-record lookup may take before its row keeps the
  /// text-search hit. The Open Food Facts client waits up to 60 s, and the
  /// review screen waits for every row, so one slow product read would
  /// hold the whole meal on a spinner.
  static const _fullRecordTimeout = Duration(seconds: 5);

  final _log = Logger('ResolveParsedMealsUseCase');

  final SearchProductsUseCase _searchProductsUseCase;

  ResolveParsedMealsUseCase(this._searchProductsUseCase);

  /// Resolves every item concurrently. The two sources are independent and
  /// each already degrades to local-only results on failure inside
  /// `SearchProductsUseCase`, so one source being down does not fail the
  /// batch — it just narrows the candidate list.
  Future<List<ResolvedMealItem>> resolve(List<ParsedMealItem> items) async {
    if (items.isEmpty) return const [];
    return Future.wait(items.map(_resolveOne));
  }

  /// What may be logged for [query] out of one search.
  ///
  /// The top candidate is logged without the user picking it, and their own
  /// foods stand above every database result. So one that only holds the
  /// words of the query somewhere in its name, which is enough for a list
  /// they read (#1752), is left out here: "Milk chocolate" must not become
  /// their "Chocolate cake with milk". [mealFitsUnread] is the rule. A copy
  /// they logged under a name that does fit stands in for it.
  ///
  /// A source that fails contributes nothing instead of failing the item.
  Future<({List<MealEntity> meals, bool failed})> _search(
    String query,
    Future<SearchProductsResult> Function() run,
  ) async {
    try {
      final result = await run();
      return (
        meals: [
          ...result.renamedCopies,
          ...result.meals.where(
            (meal) => !_isOwn(meal) || mealFitsUnread(meal, query),
          ),
        ],
        failed: result.remoteSourceFailed,
      );
    } catch (e, stackTrace) {
      _log.warning(
        'A food source failed during bulk resolution',
        e,
        stackTrace,
      );
      return (meals: const <MealEntity>[], failed: true);
    }
  }

  /// The user's own foods that may be logged for [userQuery], best first.
  ///
  /// On the device only: the databases are asked by [ParsedMealItem.query],
  /// which is in the language they are searched in. For the same reason a
  /// database food in the search cache is left out here. "pan" is bread in
  /// Spanish, and not the "Pan pizza" an earlier search left there.
  Future<({List<MealEntity> meals, bool failed})> _searchOwn(
    String? userQuery, {
    required bool counted,
  }) async {
    if (userQuery == null) return (meals: const <MealEntity>[], failed: false);
    final result = await _search(
      userQuery,
      () => _searchProductsUseCase.searchOFFProductsByString(
        userQuery,
        skipRemote: true,
      ),
    );
    final own = result.meals.where(_isOwn).toList();
    return (
      meals: rankForResolution(
        mergeAndRankMeals(own, const [], userQuery),
        userQuery,
        counted: counted,
      ),
      failed: result.failed,
    );
  }

  static bool _isOwn(MealEntity meal) =>
      meal.source == MealSourceEntity.custom ||
      meal.source == MealSourceEntity.recipe;

  Future<ResolvedMealItem> _resolveOne(ParsedMealItem item) async {
    final query = item.query;
    final counted = _isCounted(item);

    // Both entry points run in parallel. `searchFDCFoodByString` queries
    // Supabase despite the name, and `forResolution` asks for the page
    // this class auto-selects from: cut with the row's `has_portion`
    // column read, so a portion-bearing record the ranking below would
    // pick is not lost before it is scored (#1190). The Food tab's page
    // is the same search cut without it (#1164).
    //
    // Each is guarded separately rather than wrapped in a single
    // `Future.wait`, which fails fast: one source erroring must narrow the
    // candidate list, never fail the item or the batch. `SearchProductsUseCase`
    // already degrades internally via `_safeRemoteCall`, so this should not
    // trigger today — it is here so that a future change there cannot turn a
    // transient network error into a lost row.
    final results = await Future.wait([
      _search(
        query,
        () => _searchProductsUseCase.searchOFFProductsByString(query),
      ),
      _search(
        query,
        () => _searchProductsUseCase.searchFDCFoodByString(
          query,
          forResolution: true,
        ),
      ),
      _searchOwn(item.userQuery, counted: counted),
    ]);
    final ownByUserQuery = results[2].meals;

    // mergeAndRankMeals still does the work only it does: dedup across
    // sources, near-duplicate collapsing, and keeping the user's own
    // content in a tier above remote results.
    final merged = mergeAndRankMeals(results[0].meals, results[1].meals, query);

    // Then re-order within those tiers with the inflection-tolerant score.
    // The shared ranker scores `eggs` against `Egg` at exactly 0.0, and
    // this class auto-selects the top candidate, so its ordering alone is
    // not safe to log from. See resolver_relevance.dart.
    var ranked = rankForResolution(merged, query, counted: counted);
    // No product can lead over an own food, so none is looked up then.
    if (counted && ownByUserQuery.isEmpty) {
      ranked = rankForResolution(
        await _withFullOffRecords(ranked, query),
        query,
        counted: true,
      );
    }

    // Their own word for it first, then what the English name finds. A food
    // both find is listed once.
    final ownKeys = {for (final meal in ownByUserQuery) mealSearchKey(meal)};
    ranked = [
      ...ownByUserQuery,
      ...ranked.where((meal) => !ownKeys.contains(mealSearchKey(meal))),
    ];

    if (ranked.isEmpty) {
      return ResolvedMealItem(
        parsed: item,
        candidates: const [],
        selectedIndex: 0,
        confidence: 0.0,
        searchFailed: results.any((result) => result.failed),
      );
    }

    return ResolvedMealItem(
      parsed: item,
      candidates: ranked,
      selectedIndex: 0,
      confidence: scoreMealForResolution(
        ranked.first,
        ownByUserQuery.isEmpty ? query : item.userQuery!,
      ),
    );
  }

  /// True when [item]'s number is a count rather than a weight: no unit at
  /// all (`2 Eier`), or a serving (`3 serving`, a model's answer to "three
  /// slices"). Those are the rows `BulkAddRow.amountNeedsCheck` holds back
  /// on a food with no `servingQuantity`.
  static bool _isCounted(ParsedMealItem item) {
    final unit = item.unit;
    return item.quantity != null && (unit == null || isPortionUnit(unit));
  }

  /// [ranked] with the full Open Food Facts record in place of each thin
  /// text-search hit that could still win once its serving is known.
  ///
  /// A text-search hit carries no serving fields — the Search-a-licious
  /// index does not hold them (`MealEntity.detailed`) — so under a count
  /// every Open Food Facts candidate looked uncountable, and the row was
  /// held back on a product that may well declare one: "2 Eier" matched
  /// "Eier / Lidl" and ended at "Add 0 items" (#1472). Meal detail and the
  /// + on a search result already swap the full record in before they
  /// pick a default; this does the same before the resolver picks.
  ///
  /// The serving comes from the product record, never from the model,
  /// which only ever said "2". A product whose full record has no serving
  /// either stays uncountable, and its row is held back exactly as before.
  ///
  /// Only hits that could overtake the best sort score in the list are
  /// looked up. A full record that declares a serving sorts at its text
  /// score plus [detailedBonus], capped at 1.0 ([_scoreOnceDetailed]), so a
  /// hit that does not beat that score even then cannot lead. Without the
  /// bonus the bound skipped a winner: a detailed "Apple" with no serving
  /// sorts at 0.85 on `apple`, and thin "Apples" at 0.833 is 0.863 once
  /// detailed. None when the first candidate is the user's own, which no
  /// remote record outranks. A lookup that fails, or takes longer than
  /// [_fullRecordTimeout], leaves the thin hit where it was.
  Future<List<MealEntity>> _withFullOffRecords(
    List<MealEntity> ranked,
    String query,
  ) async {
    if (ranked.isEmpty) return ranked;
    if (_isOwn(ranked.first)) return ranked;
    // The best score, which is not the first candidate's where
    // `rankForResolution` put a lower-scored record that can scale an
    // amount first (#1231).
    final bar = ranked
        .map((meal) => rankScoreForResolution(meal, query, counted: true))
        .reduce(math.max);
    final thin = ranked
        .where(
          (meal) =>
              meal.source == MealSourceEntity.off &&
              !meal.detailed &&
              cannotHonourCount(meal) &&
              _scoreOnceDetailed(meal, query) > bar,
        )
        .take(_maxOffLookups)
        .toList();
    if (thin.isEmpty) return ranked;

    final full = await Future.wait(thin.map(fullOffRecord));
    final replacements = Map<MealEntity, MealEntity?>.identity();
    for (var i = 0; i < thin.length; i++) {
      replacements[thin[i]] = full[i];
    }
    return [for (final meal in ranked) replacements[meal] ?? meal];
  }

  /// What [meal] would score as a full record, which is what the resolver
  /// clamps it to: one already at 1.0 gains nothing from the bonus.
  static double _scoreOnceDetailed(MealEntity meal, String query) =>
      (scoreMealForResolution(meal, query) + detailedBonus).clamp(0.0, 1.0);

  /// The full Open Food Facts record behind [meal], or null when it is not a
  /// thin search hit or the lookup failed.
  Future<MealEntity?> fullOffRecord(MealEntity meal) async {
    try {
      return await _searchProductsUseCase
          .fetchFullOffRecord(meal)
          .timeout(_fullRecordTimeout);
    } catch (e, stackTrace) {
      _log.warning(
        'Could not fetch the full Open Food Facts record for ${meal.code}',
        e,
        stackTrace,
      );
      return null;
    }
  }
}
