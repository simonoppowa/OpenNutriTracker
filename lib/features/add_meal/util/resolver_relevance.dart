/// Relevance scoring for the bulk-add resolver (#601), deliberately kept
/// separate from `meal_relevance_ranker.dart`.
///
/// **Why a second scorer instead of fixing the first one.** The shared
/// ranker compares token *sets* for exact equality, so a query and a record
/// that differ only by an inflectional suffix do not intersect at all:
/// `eggs` against a record named `Egg` scores exactly 0.0, while
/// `Cadbury Creme Eggs` — which contains the literal plural — scores well
/// above it. Typed search hides this because the user sees the list and
/// picks; the resolver does not, because it auto-selects the top candidate,
/// so the same flaw turns into a silently wrong food in the diary.
///
/// The shared ranker is used by the live search screen, where its current
/// behaviour is what people already rely on. #601 therefore fixes the
/// ordering *here*, for the resolver only, and leaves that file alone.
///
/// The text agreement itself — soft prefix matching, and which of a
/// backend record's qualifiers a query names by it — lives in
/// `soft_text_score.dart`, because the data source's cut of the backend's
/// hundred rows to the twenty this scorer sees must apply the same rule
/// (#1170). What is here is the entity: brand, the quality tie-breakers,
/// the no-portions penalty, and the order among equals.
library;

import 'package:collection/collection.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/util/backend_title.dart';
import 'package:opennutritracker/features/add_meal/util/soft_text_score.dart';

/// Quality tie-breakers, matching the shared ranker so that near-equal text
/// matches resolve the same way in both places.
///
/// The detail bonus is public because the resolver's full-record lookup
/// has to know what a thin hit gains once it is detailed (#1472).
const detailedBonus = 0.03;
const _machineTranslatedPenalty = 0.03;

/// Taken off a backend record that carries no labelled portion (#1164) —
/// here, where [scoreMealForResolution] reads it off the fetched portions,
/// and at the data source's cut of the backend's hundred rows to the
/// twenty this scorer sees, where `rankAndTruncateFoodsByName` reads it
/// off the row's `has_portion` column (#1190). One constant, because the
/// two must invert the same gaps: a portionless exact title at 1.0 and a
/// portion-bearing soft match at 0.857 change places at 0.15 in both, or
/// the cut keeps twenty rows the resolver ranks behind the one it cut.
/// The Food tab still knows nothing of it: its page is cut by the same
/// function with the column unread (`forResolution` false), and its
/// ranker never sees a portion.
///
/// The resolver's output is logged with an amount, and at that point a
/// record that can scale one is worth more than one that cannot. The case
/// this is for is an exact title with nothing behind it: the BLS record
/// "Orange juice" matches the query letter for letter and wins outright
/// over the survey records that actually carry fl-oz and juice-box rows.
/// The Food tab's plain search is untouched — `scoreMealRelevance` knows
/// nothing of this — because a German reader browsing the list wants the
/// native BLS record where it is, and the portionless record stays in the
/// candidate list either way.
///
/// The size is the one #1164 decided, and it works because both records
/// are scored on their title (`MealEntity.scoringName`): the survey's
/// "Orange juice, 100%, NFS" — its plain record; there is no row named
/// just "Orange juice, 100%" — is titled "Orange juice" and scores 1.0
/// exactly as the BLS record does, so at 0.85 the BLS record drops behind
/// it. Scored on its description it would sit at 0.667, this scorer being
/// harder on extra tokens than the shared ranker, and the penalty would
/// not reach: that was the measured order for one revision of this
/// branch. The test pins the order, so a change to the size is a
/// deliberate one and not a side effect.
///
/// "No labelled portion" is read off `MealEntity.portions`, which only a
/// fresh backend result carries: `MealDBO` does not persist portions. On
/// the resolver's real path `SearchProductsUseCase` lists cached copies
/// ahead of fresh ones, and for a record this search's page returned it
/// puts the fresh entity in the cached copy's place, so the penalty and
/// the portions key see the page as the backend sent it. A record held
/// only in the cache — from an earlier search, or the whole pool when the
/// remote is down — has no portions to show and is penalised whatever the
/// backend has for it. It is still scored on its title, which derives
/// from the name the cache does keep, so a cached sibling trails the
/// fresh ones by this penalty alone: 0.85 against 1.0, above the
/// confidence floor. That is a gap between this rule and the data it is
/// given, not something the rule can see; #1164's review records it.
///
/// A fresh result with no portions is read one more way. The page's
/// portions come from a second call after the search itself, and when
/// that call fails the page arrives whole and every record on it is bare
/// — not because the backend has no portion for any of them, but because
/// nobody could ask. Penalising the whole page for that reported a search
/// that succeeded as a guess (a 0.5 match at 0.35, under the floor) and
/// put a bare backend record behind an OFF product it had outscored
/// (#1170 review). `ProductsRepository` marks those entities
/// `MealEntity.portionsUnavailable`, and this penalty stands down for
/// them: the record is scored on its text alone, as if the question had
/// not been asked, which is the truth of it. The flag is not persisted
/// either, so a cached copy is never "unavailable" — it is penalised as
/// above, and the entity's comment says why that is the right answer for
/// a row the page did not return.
const noPortionsPenalty = 0.15;

/// How many characters longer than the shortest of its siblings a backend
/// record may be and still count as equally short (#1231).
///
/// Between "Coffee, Latte" and "Coffee, brewed" the one letter says which
/// word is longer, not which record is less qualified. Two covers that and
/// a translation's small shifts: "Kaffee, gebrüht", if that is what the
/// backend calls it, is two longer than "Kaffee, Latte". The recorded data
/// does not hold that name. It is no wider because the portions decide
/// inside it,
/// and further out they pick the dish over the staple: at four, "green
/// tea" moves from "Tea, hot, leaf, green" (5 portions) to "Tea, iced,
/// bottled, green" (11). A name in a script without spaces has no such
/// window, because two characters there are a word.
const _nearLength = 2;

/// FNDDS's "not further specified", which the translations keep as it is.
const _notFurtherSpecified = 'nfs';

/// How the backend's names say "raw", in English and in German.
const _raw = {'raw', 'roh'};

/// The heading the survey files its fish under, as the backend's names
/// spell it: English, and German, the one language it is translated into.
const _fishHeadings = {'fish', 'fisch'};

/// Scores [meal] against [query] on a 0.0-1.0 scale, tolerant of
/// inflectional suffixes. Brand-only matches count for less than the same
/// match on the name, as in the shared ranker.
///
/// As in the shared ranker, a backend record is scored on its title
/// rather than the description it shows (`MealEntity.scoringName`), plus
/// whichever of its qualifiers the query names. The title is what makes
/// the tie-break in [_sorted] reachable at all: every token past the one
/// that matched costs, so scored on descriptions "Egg, creamed" (two
/// tokens) beat "Egg, whole, boiled or poached" (five) on `egg` outright,
/// and the tie-break never saw the family (#1164). The named qualifiers
/// are what keep the tie-break out of a query that has already chosen:
/// on `dried apple` the title alone scored every "Apple" at 0.667 and the
/// tie-break logged "Apple, raw"; with `dried` read off "Apple, dried"
/// that record is 1.0 and its siblings stay at 0.667. The
/// soft agreement covers the qualifier too — `egg yolks` reads `yolk` —
/// and a qualifier the query does not name is never read, so a title
/// that scores 1.0 still scores 1.0 whatever follows it.
///
/// Unlike the shared ranker, a backend record with no labelled portion
/// loses [noPortionsPenalty] — see there for why the Food tab never does,
/// and why the data source's cut takes the same amount off.
double scoreMealForResolution(MealEntity meal, String query) {
  final queryTokens = tokenize(query);
  if (queryTokens.isEmpty) return 0.0;

  final nameScore = scoreText(
    meal.scoringName,
    queryTokens,
    qualifiers: meal.scoringQualifiers,
  );
  final brandScore = scoreText(meal.brands, queryTokens);
  var score = nameScore >= brandScore ? nameScore : brandScore * 0.6;

  if (meal.detailed) score += detailedBonus;
  if (meal.machineTranslatedName) score -= _machineTranslatedPenalty;

  // Backend records only. `MealEntity.portions` is filled from the
  // backend's portion lookup and from nowhere else, so an Open Food Facts
  // product never carries any — penalising on emptiness alone would demote
  // every OFF product in the pool, which is not what #1164 decided. The
  // `fdc` source tag covers every backend source (see
  // `MealEntity.backendSource`), so BLS and INDB records are in scope.
  // And only where the emptiness is the backend's answer: a record whose
  // lookup failed is bare for a reason that says nothing about it (see
  // [noPortionsPenalty]).
  if (_hasNoPortion(meal)) score -= noPortionsPenalty;

  return score.clamp(0.0, 1.0);
}

/// True when [meal] is a backend record that shows no labelled portion,
/// unless the lookup for them failed. A copy read back from the search
/// cache counts as having none, whatever the backend has for it (see
/// [noPortionsPenalty]).
bool _hasNoPortion(MealEntity meal) =>
    meal.source == MealSourceEntity.fdc &&
    meal.portions.isEmpty &&
    !meal.portionsUnavailable;

/// True when [meal], as the review row will hold it, has nothing a count
/// can be read as — no `servingQuantity` — so `BulkAddRow` holds a counted
/// row on it back from the batch (#973).
///
/// Backend records are left out because [noPortionsPenalty] already
/// speaks for them: their serving is the portion `food_summary` picked,
/// and a record with no portion is penalised whether or not a count was
/// given. Everything else carried no such rule, and an Open Food Facts
/// text-search hit is a thin projection with no serving fields at all
/// (`MealEntity.detailed`), so under a count every one of them sorted as
/// if it could be counted and none of them could (#1472).
bool cannotHonourCount(MealEntity meal) =>
    meal.source != MealSourceEntity.fdc && meal.servingQuantity == null;

/// The score the resolver sorts by: [scoreMealForResolution], less
/// [noPortionsPenalty] when the item gave a count ([counted]) and [meal]
/// cannot honour it ([cannotHonourCount]).
///
/// The same size as the backend's penalty because it is the same
/// question — can this record scale the amount the row will log — asked
/// of the records that one does not reach. And it buys only a near-tie:
/// "Eier" with no serving drops to 0.85 behind "Eier" with one at 1.0,
/// but stays ahead of "Eier Benedict" (0.637) whatever that one carries.
/// A held-back row is a prompt; a confidently wrong food is not.
///
/// Ordering only. The confidence the review screen reads is still
/// [scoreMealForResolution] — how well the text matched — and a row that
/// cannot honour its count already says so through `amountNeedsCheck`;
/// marking it a guess as well would put two warnings on one decision.
double rankScoreForResolution(
  MealEntity meal,
  String query, {
  bool counted = false,
}) {
  final score = scoreMealForResolution(meal, query);
  return counted && cannotHonourCount(meal) ? score - noPortionsPenalty : score;
}

/// Re-orders [meals] for the resolver, **preserving the own-content tier**
/// that `mergeAndRankMeals` established — the user's own custom meals and
/// recipes stay ahead of remote results regardless of score, and only the
/// order *within* each tier is recomputed.
///
/// Equal scores are broken by the length of the description, then by the
/// number of labelled portions, and then the sort is stable, so what is
/// left of a tie keeps the order the shared ranker left it in — see
/// [_sorted]. A remote record that leads on its title alone may then give
/// way to one that can scale an amount — see [_preferPlainFish].
///
/// [counted] is true when the item gave a number with no weight to read
/// it as — `2 Eier`, or `3 serving` — and then a record that cannot
/// honour it sorts [noPortionsPenalty] lower ([rankScoreForResolution]).
List<MealEntity> rankForResolution(
  List<MealEntity> meals,
  String query, {
  bool counted = false,
}) {
  final own = <MealEntity>[];
  final rest = <MealEntity>[];
  for (final meal in meals) {
    final isOwn =
        meal.source == MealSourceEntity.custom ||
        meal.source == MealSourceEntity.recipe;
    (isOwn ? own : rest).add(meal);
  }
  return [
    ..._sorted(own, query, counted),
    ..._preferPlainFish(_sorted(rest, query, counted), query),
  ];
}

/// [ranked] with the survey's plain record of a fish first, where the
/// leader only has the query as its title and cannot scale an amount
/// (#1231).
///
/// The survey files its fish under one heading: its salmon is "Fish,
/// salmon, NFS", titled "Fish", 0.667 on `salmon`. The SR Legacy "Salmon,
/// sockeye, canned, total can contents" has the exact title, so it leads
/// at 0.85 with no portion to log. On the plural `Lachse` the title is
/// still all the query names ([_onlyNames]).
///
/// Only that record takes the lead ([_plainFish]), and only for the food
/// the leader is titled as, with a portion and with fewer words than the
/// leader. Any other heading may be a
/// dish: "Pie, rhubarb" and "Cookie, chocolate, NFS" look the same as the
/// fish does, and with "Rhubarb, raw" missing from the list the pie won
/// over "Rhubarb, frozen, uncooked". The rest of the order, and every
/// score, is untouched.
List<MealEntity> _preferPlainFish(List<MealEntity> ranked, String query) {
  if (ranked.isEmpty) return ranked;
  final leader = ranked.first;
  final food = tokenize(leader.scoringName);
  if (!_hasNoPortion(leader) || !_onlyNames(tokenize(query), food)) {
    return ranked;
  }

  final fish = ranked.firstWhereOrNull(
    (meal) =>
        meal.source == MealSourceEntity.fdc &&
        meal.portions.isNotEmpty &&
        _sameTokens(_plainFish(meal.name), food),
  );
  if (fish == null ||
      tokenize(fish.name).length >= tokenize(leader.name).length) {
    return ranked;
  }
  return [
    fish,
    for (final meal in ranked)
      if (!identical(meal, fish)) meal,
  ];
}

/// The fish [name] is the survey's plain record of — `salmon` for "Fish,
/// salmon, NFS": the heading, the fish, the marker, and nothing else — or
/// nothing when it is no such record.
Set<String> _plainFish(String? name) {
  final parts = [for (final part in (name ?? '').split(',')) tokenize(part)];
  final isPlain =
      parts.length == 3 &&
      parts[0].length == 1 &&
      _fishHeadings.contains(parts[0].single) &&
      _sameTokens(parts[2], const {_notFurtherSpecified});
  return isPlain ? parts[1] : const {};
}

/// True when every one of [queryTokens] is a word of [food], give or take
/// an inflection: `lachse` for "Lachs", and not `canned salmon` for
/// "Salmon".
bool _onlyNames(Set<String> queryTokens, Set<String> food) =>
    food.isNotEmpty &&
    queryTokens.every(
      (token) => food.any((word) => tokenSimilarity(token, word) > 0),
    );

bool _sameTokens(Set<String> a, Set<String> b) =>
    const SetEquality<String>().equals(a, b);

/// The backend's [rows] cut to the page the resolver picks from: the first
/// [size] of the resolver's own order ([_ordered]), and every row that
/// could still lead once the portions are counted.
///
/// The cut runs before any portion is fetched. It has [hasPortion], which
/// says whether there is one and not how many, and which is null for a
/// backend that does not send the column. So two kinds of row stay on the
/// page past [size] (#1231):
///
/// * the whole leading window of equally short names, in which the count
///   decides. "Coffee, brewed" was dropped behind twenty siblings one or
///   two letters shorter. With no portion in the window there is nothing
///   to count, and it is cut like the rest.
/// * the record [_preferPlainFish] looks for, which the text score puts
///   behind every row titled as the query.
///
/// With the column sent, the resolver therefore picks from the page what
/// it would pick from all the rows. [score] is the caller's, and what it
/// leaves out is listed at `rankAndTruncateFoodsByName`.
List<T> pageForResolution<T>(
  List<T> rows,
  String query, {
  required int size,
  required double Function(T row) score,
  required String? Function(T row) name,
  required bool? Function(T row) hasPortion,
}) {
  final ordered = _ordered(
    rows,
    (row) => (
      score: score(row),
      name: name(row),
      fromBackend: true,
      portions: hasPortion(row) == true ? 1 : 0,
    ),
  );
  final window = ordered
      .takeWhile(
        (entry) =>
            entry.score == ordered.first.score &&
            entry.length == ordered.first.length,
      )
      .toList();
  final undecided = window.any((entry) => hasPortion(entry.item) != false);
  final kept = undecided && window.length > size ? window.length : size;

  final queryTokens = tokenize(query);
  return [
    for (final (index, entry) in ordered.indexed)
      if (index < kept ||
          hasPortion(entry.item) != false &&
              _onlyNames(queryTokens, _plainFish(name(entry.item))))
        entry.item,
  ];
}

/// Highest score first; among equal scores, the shortest description
/// first, then the most labelled portions; stable after that.
///
/// Backend siblings — one score, one title — within [_nearLength] of the
/// shortest of them count as equally short (#1231), and among those the
/// one marked [_notFurtherSpecified] goes first, then the one that is only
/// [_raw], then the portions, then the exact length. So "Coffee, brewed"
/// (14 characters, 7 portions) is ahead of "Coffee, Latte" (13, 5) and
/// "Coffee, Cuban" (13, 2). The marker is read after the score and the length, never before: without it
/// "Muffin, fruit" (7) would take "Muffin, NFS" (5), and read first it
/// chases long names such as "Chicken, meatless, NFS" (#1164). Raw has its
/// place because "baked" and "dried" are just two letters longer, and
/// "Apple, baked" must not win by being counted in more ways.
///
/// The tie-break exists because the text score cannot tell siblings apart
/// on a query that names only their family. Backend records are scored on
/// their title (#1164), and a family of FDC survey records — "Apple, raw",
/// "Apple, dried", "Apple, baked", all titled "Apple" — scores identically
/// on the query `apple`, so whichever the pool happened to list first was
/// logged. The resolver auto-selects, so that order has to mean something.
/// A query that names a qualifier — `dried apple` — is not a tie: the
/// record carrying it scores above its siblings and the keys are never
/// consulted (see [scoreMealForResolution]).
///
/// The description's length is the first key because among siblings the
/// shorter description is the less qualified one, and the less qualified
/// one is the everyday form: "Potato, NFS" before "Potato, baked, NFS"
/// before "Potato, baked, peel not eaten". Siblings that reach this key
/// share a title — every "Milk" is "Milk" — so it is the name that is
/// measured, not the title that was scored. The decision first put the
/// portions ahead of it, on the theory that FNDDS gives its everyday form
/// the most ways to count it, and on the small families that was so:
/// "Apple, raw" carries 7 deliverable portions to 2 for dried and baked.
/// Measured over the 39 survey families with more than twenty members it
/// was not: FDC measures a dish in more ways than its ingredient, so
/// "most portions, then shortest" picked a specific dish over the generic
/// record in most of them — Potato → "Potato, french fries, fast food",
/// Beef → "Beef, ground, patty", Bread → "Bread, French or Vienna, whole
/// wheat", Pasta → "Pasta, whole grain, with cream sauce, ready-to-heat",
/// Cheese → Cheddar, Tea → "Tea, iced, bottled, black". "Shortest
/// description, then most portions" lands on the generic record — Potato,
/// NFS; Beef, NFS; Pasta, cooked; Cheese, NFS; Pork, NFS; Turkey, NFS;
/// Soup, NFS; Crackers, NFS; Muffin, NFS; Pretzels, NFS; Milk, NFS; Apple,
/// raw; Banana, raw; Orange juice, 100%, NFS — and misses egg ("Egg,
/// creamed", 12 characters, over "Egg, whole, raw", 15) and tea ("Tea,
/// ginger"). It missed coffee and bread ("Bread, rye", 10, over "Bread,
/// white", 12) too, until [_nearLength]. That was measured family by
/// family, and since Backend#10 (applied 2026-09-13) it is what the app
/// does on the pool it is handed: the backend orders its hundred by
/// deliverable portion, then title equal to the term, then length, so a
/// family the query names arrives whole and shortest-first — `potato` is
/// handed a hundred rows titled "Potato", where the order before it
/// (portion, then id) handed it beef stews and left the family at ranks
/// 128 to 488, and `bread` is handed "Bread, rye" first, where it was rank
/// 157 and never arrived. The pinned known misses on the real pools are
/// egg and rice ("Rice, fried, NFS", 16 characters, over "Rice, cooked,
/// NFS", 17 — a dish, as creamed egg is); the siblings are one tap away
/// on the review screen. The portions key is second for the case the
/// length cannot settle: "Milk, whole" and "Milk, human" are eleven
/// characters each, and whole carries 3 deliverable portions to human's
/// 2. Declined: reading FNDDS's own markers (`NFS`, `raw`) as the first
/// key — a word list about FDC naming living in the ranker, and only 143
/// of the 555 short-title groups have an NFS record at all.
///
/// The keys only act on a tie, and they are only as good as the tie they
/// are handed. "Bread, rice" and "Chips, rice" are in the live pool for
/// `rice`, titled "Bread" and "Chips"; the query names the `rice` they
/// carry past the title, so they score 0.667 on it — what an OFF product
/// called "Bread rice" scores — and never tie the plain record's 1.0.
/// Scored on their descriptions they were two-token names that outscored
/// the three-token plain record, which is the miss the title scoring
/// removed; and "Pie, apple", titled "Pie", scores 0.667 on `apple` under
/// the plain record's 1.0. The same title derivation, the same scorer
/// ([scoreText], qualifiers named by [namedQualifiers]) and the same sort
/// ([_ordered]) cut the backend's hundred to the page the resolver sees
/// ([pageForResolution]), so the record this sort would pick from the
/// hundred is on the page — up to what the cut does not read. It runs
/// before any portion is fetched, where this sort's third key and
/// [noPortionsPenalty] read them; since #1190 it reads the row's
/// `has_portion` column instead, the boolean shadow of the count, takes
/// the penalty from it, and keeps every row the count could still put
/// first. Where the backend does not send the column no penalty is taken
/// at the cut, and
/// `muffins` — the penalty inverting the 0.143 between an exact plural
/// title and the soft singular — is lost at the cut; the translation cut
/// is handed the row's source and does not read it, where
/// [_machineTranslatedPenalty] does. The comment at the cut says exactly
/// what that leaves open, and `resolver_sibling_selection_test` pins
/// each case.
///
/// Every record that is not a fresh backend result has no portions, so
/// among OFF products or cached meals the portions key is always a tie and
/// what decides after the length is the order the shared ranker left. The
/// length key acts on OFF too — two equal-scoring OFF products used to keep
/// their popularity order — and that is the decision's "shortest
/// description", which was not limited to backend records. The portions
/// key is bounded on the resolver's real path: `MealDBO` does not persist
/// portions, so a backend record the search cache holds and this search's
/// page did not return ties on it with everything, whatever the backend has
/// for it — see [noPortionsPenalty]. (A record the page did return reaches
/// here as the fresh entity, portions and all.)
List<MealEntity> _sorted(List<MealEntity> meals, String query, bool counted) {
  final ordered = _ordered(
    meals,
    (meal) => (
      score: rankScoreForResolution(meal, query, counted: counted),
      name: meal.name,
      fromBackend: meal.source == MealSourceEntity.fdc,
      portions: meal.portions.length,
    ),
  );
  return [for (final entry in ordered) entry.item];
}

/// What the order reads of a record, so that a backend row can be sorted
/// before there is an entity for it.
typedef _SortKey = ({
  double score,
  String? name,
  bool fromBackend,
  int portions,
});

/// [items] in the order [_sorted] describes, each with the score and the
/// length it was sorted by. The one implementation for the resolver and
/// for the cut that chooses its page ([pageForResolution]).
List<({T item, double score, int length})> _ordered<T>(
  List<T> items,
  _SortKey Function(T item) keyOf,
) {
  // Parallel records rather than a map: MealEntity's Equatable props are
  // just [code, name], so two rows from different sources can compare equal
  // and would collide on a map key.
  final decorated = [
    for (final item in items)
      if (keyOf(item) case final key)
        (
          item: item,
          key: key,
          nameLength: (key.name ?? '').length,
          // Per family of siblings rather than per score, so that neither
          // another family nor a product that happens to tie moves the
          // window.
          family: key.fromBackend
              ? (key.score, deriveTitle(key.name ?? ''))
              : null,
        ),
  ];

  final shortest = <(double, String), int>{};
  for (final (item: _, key: _, :nameLength, :family) in decorated) {
    if (family == null) continue;
    shortest.update(
      family,
      (other) => nameLength < other ? nameLength : other,
      ifAbsent: () => nameLength,
    );
  }

  final keyed = [
    for (final (:item, :key, :nameLength, :family) in decorated)
      (
        item: item,
        score: key.score,
        length: _sortLength(key.name ?? '', shortest[family]),
        marker: key.fromBackend ? _markerRank(key.name ?? '') : 2,
        portions: key.portions,
        nameLength: nameLength,
      ),
  ];
  mergeSort(
    keyed,
    compare: (a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      // The name, not the title that was scored. Siblings that reach this key
      // share a title — every "Milk" is "Milk" — so its length says nothing;
      // the description is where they differ, and the shorter one is the
      // less qualified: "Milk, NFS" before "Milk, whole".
      final byLength = a.length.compareTo(b.length);
      if (byLength != 0) return byLength;
      final byMarker = a.marker.compareTo(b.marker);
      if (byMarker != 0) return byMarker;
      final byPortions = b.portions.compareTo(a.portions);
      if (byPortions != 0) return byPortions;
      return a.nameLength.compareTo(b.nameLength);
    },
  );
  return [
    for (final entry in keyed)
      (item: entry.item, score: entry.score, length: entry.length),
  ];
}

/// Where a backend [name] stands among equally short siblings: marked
/// [_notFurtherSpecified], then its title and [_raw] alone, then the rest.
int _markerRank(String name) {
  if (tokenize(name).contains(_notFurtherSpecified)) return 0;
  final qualifiers = tokenize(deriveQualifiers(name));
  return qualifiers.length == 1 && _raw.contains(qualifiers.single) ? 1 : 2;
}

/// The length [name] is sorted by: [shortest], the shortest of its backend
/// siblings, when it is within [_nearLength] of it, and its own otherwise.
/// Null [shortest] is a record with no backend siblings.
int _sortLength(String name, int? shortest) {
  if (shortest == null || isUnspaced(name)) return name.length;
  return name.length <= shortest + _nearLength ? shortest : name.length;
}
