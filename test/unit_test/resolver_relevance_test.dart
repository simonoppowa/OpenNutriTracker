import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_portion_entity.dart';
import 'package:opennutritracker/features/add_meal/util/meal_relevance_ranker.dart';
import 'package:opennutritracker/features/add_meal/util/resolver_relevance.dart';

MealEntity meal(
  String name, {
  MealSourceEntity source = MealSourceEntity.off,
  String? brands,
  String? code,
  int portions = 0,
  bool portionsUnavailable = false,
  bool detailed = false,
  double? servingQuantity,
  bool machineTranslatedName = false,
}) => MealEntity(
  code: code ?? name,
  name: name,
  brands: brands,
  thumbnailImageUrl: null,
  mainImageUrl: null,
  url: null,
  mealQuantity: null,
  mealUnit: null,
  servingQuantity: servingQuantity,
  machineTranslatedName: machineTranslatedName,
  servingUnit: null,
  servingSize: null,
  source: source,
  detailed: detailed,
  nutriments: MealNutrimentsEntity.empty(),
  portionsUnavailable: portionsUnavailable,
  portions: [
    for (var i = 0; i < portions; i++)
      MealPortionEntity(
        label: '1 portion $i',
        gramWeight: 100,
        localized: false,
      ),
  ],
);

List<String> names(List<MealEntity> meals) => [for (final m in meals) m.name!];

void main() {
  group('inflection tolerance — the reason this scorer exists', () {
    test('a plural query ranks the singular record above a branded plural', () {
      // The shared ranker scores 'eggs' against 'Egg' at exactly 0.0
      // (token sets don't intersect, no contains, no prefix) while
      // 'Cadbury Creme Eggs' contains the literal plural and scores well
      // above it. Since the resolver auto-selects the top candidate, that
      // ordering would put a chocolate egg in the diary.
      const query = 'eggs';
      final rows = [meal('Cadbury Creme Eggs'), meal('Egg')];

      expect(names(rankForResolution(rows, query)).first, 'Egg');

      // Guard the premise: if the shared ranker is ever fixed, this test
      // should be revisited rather than silently passing for a new reason.
      expect(scoreMealRelevance(meal('Egg'), query), 0.0);
    });

    test('a multi-token generic beats a long branded name containing it', () {
      const query = 'black coffee';
      final rows = [
        meal('Nescafé Black Coffee Instant Refill 200g'),
        meal('Coffee'),
      ];

      expect(names(rankForResolution(rows, query)).first, 'Coffee');
    });

    test('German plural resolves to the singular record', () {
      // 'Eier' -> 'Ei' shares only two characters, which is below the
      // normal prefix floor — the floor relaxes for tokens shorter than
      // it so genuinely short words are not excluded by their own length.
      final rows = [meal('Eiersalat mit Mayonnaise'), meal('Ei')];

      expect(names(rankForResolution(rows, 'Eier')).first, 'Ei');
    });

    test('Italian and Turkish inflections resolve too', () {
      expect(
        names(
          rankForResolution([meal('Uova di quaglia'), meal('Uovo')], 'uova'),
        ).first,
        'Uovo',
      );
      expect(
        names(
          rankForResolution([
            meal('Yumurtalı ekmek'),
            meal('Yumurta'),
          ], 'yumurtalar'),
        ).first,
        'Yumurta',
      );
    });
  });

  group('the prefix guard', () {
    test('apple does not match apricot', () {
      // Both begin 'ap'. Without a floor this would score as a partial
      // match and could outrank a correct but lower-placed result.
      expect(scoreMealForResolution(meal('Apricot'), 'apple'), 0.0);
    });

    test('an unrelated word scores zero', () {
      expect(scoreMealForResolution(meal('Bicycle'), 'eggs'), 0.0);
    });

    test('an exact match still scores 1.0', () {
      expect(scoreMealForResolution(meal('Toast'), 'toast'), 1.0);
    });
  });

  group('behaviour that must not regress', () {
    test('toast still ranks the plain record first — the control', () {
      // This case already works with the shared ranker; the point of the
      // test is that the new scorer does not break it.
      final rows = [
        meal('Toast bread wholemeal sliced'),
        meal('Toast'),
        meal('Toasted sesame oil'),
      ];

      expect(names(rankForResolution(rows, 'toast')).first, 'Toast');
    });

    test('own content outranks remote results regardless of score', () {
      // A custom meal with a weaker text match must still come first —
      // the tier from mergeAndRankMeals is preserved, not re-sorted away.
      final rows = [
        meal('Egg'),
        meal('My scrambled eggs recipe', source: MealSourceEntity.custom),
      ];

      final ranked = rankForResolution(rows, 'eggs');

      expect(ranked.first.source, MealSourceEntity.custom);
      expect(names(ranked).last, 'Egg');
    });

    test('a brand-only match scores below the same match on the name', () {
      final byName = scoreMealForResolution(meal('Nescafe'), 'nescafe');
      final byBrand = scoreMealForResolution(
        meal('Instant Coffee Refill', brands: 'Nescafe'),
        'nescafe',
      );

      expect(byBrand, lessThan(byName));
      expect(byBrand, greaterThan(0.0));
    });

    test('an empty query scores zero rather than matching everything', () {
      expect(scoreMealForResolution(meal('Egg'), ''), 0.0);
      expect(scoreMealForResolution(meal('Egg'), '   '), 0.0);
    });

    test('ranking is stable for equally-scored rows', () {
      final rows = [meal('Egg', code: 'a'), meal('Egg', code: 'b')];

      final ranked = rankForResolution(rows, 'eggs');

      expect([for (final m in ranked) m.code], ['a', 'b']);
    });
  });

  group('tie-break among equal scores (#1164)', () {
    // Backend siblings are shown by their full description and score the
    // same on the one-word query for their family, so the order among them
    // is what the auto-select logs. The keys are the decision's as revised
    // in #1170 and #1231: the shortest description, where two characters
    // make no difference, then the record marked NFS or raw, then the
    // most labelled portions, the exact length, and the input order.
    test('the record with the shortest description comes first', () {
      final rows = [
        meal('Apple, dried', source: MealSourceEntity.fdc, portions: 2),
        meal('Apple, raw', source: MealSourceEntity.fdc, portions: 7),
      ];

      expect(names(rankForResolution(rows, 'apple')).first, 'Apple, raw');
    });

    test('equal lengths break on the most labelled portions', () {
      // "Milk, whole" and "Milk, human" are eleven characters each, and
      // the backend gives whole three deliverable portions to human's two.
      final rows = [
        meal('Milk, human', source: MealSourceEntity.fdc, portions: 2),
        meal('Milk, whole', source: MealSourceEntity.fdc, portions: 3),
      ];

      expect(names(rankForResolution(rows, 'milk')).first, 'Milk, whole');
    });

    test('the shorter description outranks more portions', () {
      // The keys are ordered, not summed: a shorter description with fewer
      // portions beats a longer one with more. Measured over the 39 survey
      // families with more than twenty members, the other order picked a
      // dish over its ingredient — FDC counts french fries in more ways
      // than a potato. (Within two characters they count as equally short,
      // see `resolver_tie_break_test`.)
      final rows = [
        meal(
          'Potato, french fries, NFS',
          source: MealSourceEntity.fdc,
          portions: 7,
        ),
        meal('Potato, NFS', source: MealSourceEntity.fdc, portions: 4),
      ];

      expect(names(rankForResolution(rows, 'potato')).first, 'Potato, NFS');
    });

    test('the tie-break never overrides the score', () {
      // "Eggplant" is a prefix match on `egg` (0.375) and "Egg" an exact
      // one; a description sixteen characters shorter with nine portions
      // to one does not bridge that.
      final rows = [
        meal('Eggplant, raw', source: MealSourceEntity.fdc, portions: 9),
        meal(
          'Egg, whole, boiled or poached',
          source: MealSourceEntity.fdc,
          portions: 1,
        ),
      ];

      expect(
        names(rankForResolution(rows, 'egg')).first,
        'Egg, whole, boiled or poached',
      );
    });

    test('equal score, name length and portions keep the input order', () {
      final rows = [
        meal(
          'Bread, rice',
          code: 'a',
          source: MealSourceEntity.fdc,
          portions: 5,
        ),
        meal(
          'Chips, rice',
          code: 'b',
          source: MealSourceEntity.fdc,
          portions: 5,
        ),
      ];

      List<String?> codes(List<MealEntity> meals) => [
        for (final m in meals) m.code,
      ];

      expect(codes(rankForResolution(rows, 'rice')), ['a', 'b']);
      expect(
        codes(rankForResolution(rows.reversed.toList(), 'rice')),
        ['b', 'a'],
      );
    });

    test('the input order survives a pool too large for insertion sort', () {
      // A two-record tie cannot tell a stable sort from `List.sort`: Dart
      // insertion-sorts anything under 32 elements, and that happens to be
      // stable. Above it the dual-pivot quicksort moves equal elements, so
      // forty records that tie on every key — score, name length, portions
      // — are what actually pins "stable after that".
      final rows = [
        for (var i = 0; i < 40; i++)
          meal(
            'Bread, rice',
            code: 'r$i',
            source: MealSourceEntity.fdc,
            portions: 5,
          ),
      ];

      expect(
        [for (final m in rankForResolution(rows, 'rice')) m.code],
        [for (var i = 0; i < 40; i++) 'r$i'],
      );
    });

    test('records without a name compare as zero-length names, stably', () {
      MealEntity nameless(String code) => MealEntity(
        code: code,
        name: null,
        brands: 'Milk',
        url: null,
        mealQuantity: null,
        mealUnit: null,
        servingQuantity: null,
        servingUnit: null,
        servingSize: null,
        source: MealSourceEntity.fdc,
        nutriments: MealNutrimentsEntity.empty(),
      );

      // Both match on the brand alone, so they tie on score and reach the
      // name-length key with nothing to measure, and tie on portions too.
      final ranked = rankForResolution(
        [nameless('a'), nameless('b')],
        'milk',
      );

      expect([for (final m in ranked) m.code], ['a', 'b']);
    });
  });

  group('scored on the title (#1164)', () {
    // A backend record shows its description and is scored on its title —
    // the description up to its first comma, `MealEntity.scoringName` — so
    // a family of siblings ties on the one-word query for it and the
    // tie-break above is reached. What follows the title is read only
    // where the query names it (`MealEntity.scoringQualifiers`; the next
    // group). Anything that is not a backend record — an OFF product, a
    // custom meal — is scored on its name as before.
    test('a backend record scores as a record named by its title', () {
      final titled = meal(
        'Egg, whole, raw',
        source: MealSourceEntity.fdc,
        portions: 2,
      );
      final named = meal('Egg', source: MealSourceEntity.fdc, portions: 2);

      expect(titled.scoringName, 'Egg');
      expect(
        scoreMealForResolution(titled, 'eggs'),
        scoreMealForResolution(named, 'eggs'),
      );
      expect(scoreMealForResolution(titled, 'eggs'), closeTo(0.75, 1e-9));
      expect(scoreMealForResolution(titled, 'egg'), 1.0);
    });

    test('a qualifier the query does not name is never read', () {
      // "Bread, rice" scores `bread` as a record called "Bread": the
      // `rice` behind the title is not in the query and costs nothing,
      // where the description scored whole would pay for it (0.667).
      final breadRice = meal(
        'Bread, rice',
        source: MealSourceEntity.fdc,
        portions: 5,
      );

      expect(scoreMealForResolution(breadRice, 'bread'), 1.0);
      expect(
        scoreMealForResolution(meal('Bread rice'), 'bread'),
        closeTo(0.667, 1e-3),
      );
    });

    test('an OFF product has no title and scores exactly as before', () {
      // The numbers the file header and the confidence floor were set
      // against: the inflection match, the branded superstring, the exact
      // name.
      expect(meal('Egg').scoringName, 'Egg');
      expect(meal('Egg, whole, raw').scoringName, 'Egg, whole, raw');
      expect(scoreMealForResolution(meal('Egg'), 'eggs'), closeTo(0.75, 1e-9));
      expect(
        scoreMealForResolution(meal('Cadbury Creme Eggs'), 'eggs'),
        closeTo(0.5, 1e-9),
      );
      expect(scoreMealForResolution(meal('Egg'), 'egg'), 1.0);
      expect(
        scoreMealForResolution(meal('Egg, whole, raw'), 'eggs'),
        closeTo(0.375, 1e-9),
      );
    });

    test('a shared title ties the family so the tie-break is reached', () {
      // The mirror of "the tie-break never overrides the score" above:
      // scored on their descriptions "Egg, creamed" scored 0.667 to the
      // five-token record's 0.4 and won outright; scored on their shared
      // title both are 1.0 and it is the tie-break that picks — the
      // shorter description, which is the same record for a different
      // reason, and a reason that reaches the whole family.
      final creamed = meal(
        'Egg, creamed',
        source: MealSourceEntity.fdc,
        portions: 1,
      );
      final boiled = meal(
        'Egg, whole, boiled or poached',
        source: MealSourceEntity.fdc,
        portions: 3,
      );

      expect(scoreMealForResolution(creamed, 'egg'), 1.0);
      expect(scoreMealForResolution(boiled, 'egg'), 1.0);
      expect(
        names(rankForResolution([boiled, creamed], 'egg')).first,
        'Egg, creamed',
      );
    });

    test('the name-length key measures the description, not the title', () {
      // Siblings that reach this key share a title, so its length is the
      // same on both sides and says nothing. The description is where they
      // differ: "Milk, NFS" is the less qualified record and comes first
      // although it is listed second.
      final rows = [
        meal('Milk, whole', source: MealSourceEntity.fdc, portions: 3),
        meal('Milk, NFS', source: MealSourceEntity.fdc, portions: 3),
      ];

      expect(names(rankForResolution(rows, 'milk')), [
        'Milk, NFS',
        'Milk, whole',
      ]);
    });
  });

  group('a qualifier the query names joins the title (#1164)', () {
    // Scored on the title alone, `dried apple` tied every "Apple" at 0.667
    // and the portions key logged "Apple, raw" — the qualifier the user
    // typed was the one thing the scorer could not see. A qualifier the
    // query names is read off the description and scored with the title,
    // so the record that carries it is the one that scores.
    test('the named qualifier scores with the title', () {
      final dried = meal(
        'Apple, dried',
        source: MealSourceEntity.fdc,
        portions: 2,
      );
      final raw = meal('Apple, raw', source: MealSourceEntity.fdc, portions: 7);

      // As a record called "Apple dried" scores: every token matched.
      expect(scoreMealForResolution(dried, 'dried apple'), 1.0);
      expect(
        scoreMealForResolution(dried, 'dried apple'),
        scoreMealForResolution(meal('Apple dried'), 'dried apple'),
      );
      // The sibling keeps the title-only score.
      expect(scoreMealForResolution(raw, 'dried apple'), closeTo(0.667, 1e-3));
    });

    test('the tie-break is not reached on a qualified query', () {
      // The shorter description, seven portions to two, and listed first:
      // the keys that pick "Apple, raw" on `apple` never see `dried apple`.
      final rows = [
        meal('Apple, raw', source: MealSourceEntity.fdc, portions: 7),
        meal('Apple, dried', source: MealSourceEntity.fdc, portions: 2),
      ];

      expect(
        names(rankForResolution(rows, 'dried apple')).first,
        'Apple, dried',
      );
      expect(names(rankForResolution(rows, 'apple')).first, 'Apple, raw');
    });

    test('the qualifier is matched as softly as the title', () {
      // `yolks` agrees with `yolk` four letters in, as `eggs` does with
      // `egg`: the same rule, so an inflected qualifier still names its
      // record.
      final yolk = meal(
        'Egg, yolk only, raw',
        source: MealSourceEntity.fdc,
        portions: 2,
      );
      final whole = meal(
        'Egg, whole, raw',
        source: MealSourceEntity.fdc,
        portions: 2,
      );

      expect(scoreMealForResolution(yolk, 'egg yolks'), closeTo(0.9, 1e-9));
      expect(scoreMealForResolution(whole, 'egg yolks'), closeTo(0.667, 1e-3));
    });

    test('a qualifier the title already accounts for better stays out', () {
      // On `rice`, "Puerto Rican" agrees with the query three letters in
      // (0.6). Read as named it would join the scored text and cost the
      // record 0.867 for a word the user never typed; the title accounts
      // for `rice` at 1.0, so it stays out and the record ties its
      // sibling on the title, as siblings should.
      final variant = meal(
        'Rice, white, cooked with fat, Puerto Rican style',
        source: MealSourceEntity.fdc,
        portions: 1,
      );
      final plain = meal(
        'Rice, cooked, NFS',
        source: MealSourceEntity.fdc,
        portions: 1,
      );

      expect(scoreMealForResolution(variant, 'rice'), 1.0);
      expect(
        scoreMealForResolution(variant, 'rice'),
        scoreMealForResolution(plain, 'rice'),
      );
    });

    test('a qualifier alone scores as the same words in an OFF name', () {
      // "Bread, rice" on `rice`: the title matches nothing and the named
      // qualifier is the one token that does — 0.667, exactly what an OFF
      // product called "Bread rice" gets, and under a plain "Rice" title.
      final breadRice = meal(
        'Bread, rice',
        source: MealSourceEntity.fdc,
        portions: 5,
      );

      expect(scoreMealForResolution(breadRice, 'rice'), closeTo(0.667, 1e-3));
      expect(
        scoreMealForResolution(breadRice, 'rice'),
        scoreMealForResolution(meal('Bread rice'), 'rice'),
      );
      expect(scoreMealForResolution(breadRice, 'rice'), lessThan(1.0));
      expect(scoreMealForResolution(breadRice, 'rice bread'), 1.0);
    });

    test('an OFF product has no qualifiers to name', () {
      // The comma means nothing outside a backend record: "Apple, dried"
      // as an OFF product name is scored whole, on any query.
      final off = meal('Apple, dried');

      expect(off.scoringQualifiers, isNull);
      expect(scoreMealForResolution(off, 'dried apple'), 1.0);
      expect(scoreMealForResolution(off, 'apple'), closeTo(0.667, 1e-3));
    });
  });

  group('the no-portions penalty (#1164)', () {
    test('a backend record with no labelled portion loses 0.15', () {
      final withPortions = meal(
        'Orange juice',
        source: MealSourceEntity.fdc,
        portions: 1,
      );
      final without = meal('Orange juice', source: MealSourceEntity.fdc);

      expect(scoreMealForResolution(withPortions, 'orange juice'), 1.0);
      expect(
        scoreMealForResolution(without, 'orange juice'),
        closeTo(0.85, 1e-9),
      );
    });

    test('an OFF product is never penalised for having no portions', () {
      // OFF products never carry `portions` — the list is filled from the
      // backend's lookup and nowhere else — so penalising on emptiness
      // alone would demote every OFF product, which was not decided.
      final offProduct = meal('Orange juice', source: MealSourceEntity.off);

      expect(scoreMealForResolution(offProduct, 'orange juice'), 1.0);
    });

    test('the penalty is a subtraction from the score, not a cap on it', () {
      // A brand-only match already sits well below 1.0; the penalty comes
      // off that too, rather than only pulling an exact match down to 0.85.
      final byBrand = meal(
        'Instant Coffee Refill',
        brands: 'Nescafe',
        source: MealSourceEntity.fdc,
      );
      final byBrandWithPortions = meal(
        'Instant Coffee Refill',
        brands: 'Nescafe',
        source: MealSourceEntity.fdc,
        portions: 1,
      );

      expect(
        scoreMealForResolution(byBrand, 'nescafe'),
        closeTo(
          scoreMealForResolution(byBrandWithPortions, 'nescafe') - 0.15,
          1e-9,
        ),
      );
    });

    test('the penalty is resolver-only: the shared ranker does not see it', () {
      final without = meal('Orange juice', source: MealSourceEntity.fdc);

      expect(scoreMealRelevance(without, 'orange juice'), 1.0);
    });

    test('a record whose portion lookup failed is not penalised', () {
      // The page's portions come from a second call, and when that call
      // fails every record on a page the search itself answered is bare —
      // a fact about the call, not the food. Penalised, a 0.5 match was
      // reported at 0.35, under the 0.45 floor, for a search that had
      // succeeded (#1170 review). Marked unavailable, the record is scored
      // on its text alone, as if the question had not been asked.
      final unavailable = meal(
        'Orange juice, 100%, NFS',
        source: MealSourceEntity.fdc,
        portionsUnavailable: true,
      );
      final bare = meal('Orange juice, 100%, NFS', source: MealSourceEntity.fdc);

      expect(scoreMealForResolution(unavailable, 'orange juice'), 1.0);
      expect(
        scoreMealForResolution(bare, 'orange juice'),
        closeTo(0.85, 1e-9),
      );
      // The soft match the review measured: "Egg" against three tokens is
      // 0.5, and 0.35 is a guess where 0.5 is not.
      final eggUnavailable = meal(
        'Egg, whole, raw',
        source: MealSourceEntity.fdc,
        portionsUnavailable: true,
      );
      final eggBare = meal('Egg, whole, raw', source: MealSourceEntity.fdc);
      expect(
        scoreMealForResolution(eggUnavailable, 'scrambled egg toast'),
        closeTo(0.5, 1e-9),
      );
      expect(
        scoreMealForResolution(eggBare, 'scrambled egg toast'),
        closeTo(0.35, 1e-9),
      );
    });

    test('the backend/OFF order does not flip on a failed lookup', () {
      // The other consequence the review named. An OFF product called
      // "Orange juices" scores 0.917 on `orange juice` — `juices` agrees
      // with `juice` five letters in six — and the survey title scores
      // 1.0, so the backend record leads. Under the penalty it stood at
      // 0.85 and the OFF product led instead: the order flipped on a
      // lookup neither record had a say in.
      final off = meal('Orange juices');
      final unavailable = meal(
        'Orange juice, 100%, NFS',
        source: MealSourceEntity.fdc,
        portionsUnavailable: true,
      );
      final bare = meal('Orange juice, 100%, NFS', source: MealSourceEntity.fdc);

      expect(scoreMealForResolution(off, 'orange juice'), closeTo(0.917, 1e-3));
      expect(
        names(rankForResolution([off, unavailable], 'orange juice')).first,
        'Orange juice, 100%, NFS',
      );
      // The flip itself, for a record the backend confirmed bare.
      expect(
        names(rankForResolution([off, bare], 'orange juice')).first,
        'Orange juices',
      );
    });

    test('the penalty comes off before the clamp, not after it', () {
      // An exact title with the detailed bonus stands at 1.03 before the
      // clamp. Taking 0.15 off first leaves 0.88; clamping first and then
      // subtracting would give 0.85 — the bonus silently lost — and at the
      // other end would push a non-match below zero, off the 0.0-1.0 scale
      // the confidence floor is calibrated on.
      final detailedExact = meal(
        'Orange juice',
        source: MealSourceEntity.fdc,
        detailed: true,
      );
      final noMatch = meal('Orange juice', source: MealSourceEntity.fdc);

      expect(
        scoreMealForResolution(detailedExact, 'orange juice'),
        closeTo(0.88, 1e-9),
      );
      expect(scoreMealForResolution(noMatch, 'zucchini'), 0.0);
    });
  });

  group('confidence signal', () {
    test('a strong match scores well above a weak one', () {
      final strong = scoreMealForResolution(meal('Egg'), 'eggs');
      final weak = scoreMealForResolution(
        meal('Cadbury Creme Eggs Multipack 5 Pack'),
        'eggs',
      );

      expect(strong, greaterThan(weak));
      expect(strong, greaterThan(0.5));
      expect(weak, lessThan(0.5));
    });
  });

  group('scripts without spaces between words (#623)', () {
    // `_tokenize` splits on non-letters, so a CJK phrase arrives as one
    // token and the shared-prefix rule read it as a single long word.
    test('a longer product name still matches the query', () {
      // Scored 0.0 before: `土鸡蛋` contains `鸡蛋` but does not start with
      // it, so a `zh` search could miss the product it was looking at.
      expect(scoreMealForResolution(meal('土鸡蛋'), '鸡蛋'), greaterThan(0.3));
    });

    test('a leading counter does not stop the match', () {
      // This is what removes any need for a list of measure words: the
      // parser leaves `个` on the query and the ranker copes.
      expect(scoreMealForResolution(meal('鸡蛋'), '个鸡蛋'), greaterThan(0.3));
    });

    test('an exact match still scores highest', () {
      final exact = scoreMealForResolution(meal('鸡蛋'), '鸡蛋');
      final partial = scoreMealForResolution(meal('土鸡蛋'), '鸡蛋');
      expect(exact, greaterThan(partial));
    });

    test('unrelated foods still score nothing', () {
      expect(scoreMealForResolution(meal('牛奶'), '鸡蛋'), 0.0);
    });

    test('Latin scoring is unchanged', () {
      // The property #601 was built for: a plain food outranks a branded
      // name that happens to contain the query exactly.
      final plain = scoreMealForResolution(meal('Egg'), 'eggs');
      final branded = scoreMealForResolution(
        meal('Cadbury Creme Eggs'),
        'eggs',
      );
      expect(plain, greaterThan(branded));
    });
  });

  group('a counted item prefers a record that can count it (#1472)', () {
    // `2 Eier` with no unit is held back on any record without a
    // `servingQuantity` (#973). The names are the issue's: two OFF
    // products titled "Eier" tie on the text, and only one of them
    // declares a serving.
    final lidl = meal('Eier', brands: 'Lidl', code: 'lidl');
    final aldi = meal(
      'Eier',
      brands: 'Aldi',
      code: 'aldi',
      servingQuantity: 59,
    );

    test('the one with a serving goes first under a count', () {
      expect(
        rankForResolution([lidl, aldi], 'Eier', counted: true).first.brands,
        'Aldi',
      );
    });

    test('without a count the order is what it always was', () {
      expect(rankForResolution([lidl, aldi], 'Eier').first.brands, 'Lidl');
    });

    test('a backend record with portions overtakes an OFF product without '
        'a serving it trails by less than the penalty', () {
      // A machine-translated record is 0.03 down on the same title; an
      // OFF product that cannot count `1 Vollkornbrot` is 0.15 down.
      final off = meal('Vollkornbrot', brands: 'Kaufland');
      final backend = meal(
        'Vollkornbrot',
        source: MealSourceEntity.fdc,
        code: 'fdc',
        portions: 2,
        servingQuantity: 40,
        machineTranslatedName: true,
      );

      expect(
        rankForResolution([off, backend], 'Vollkornbrot').first.source,
        MealSourceEntity.off,
      );
      expect(
        rankForResolution(
          [off, backend],
          'Vollkornbrot',
          counted: true,
        ).first.source,
        MealSourceEntity.fdc,
      );
    });

    test('a dish that can be counted does not overtake the plain food', () {
      // The German pool for "Eier" holds portions only on FDC survey
      // dishes. A held-back row is a prompt; "Eier Benedict" in the diary
      // is a wrong food.
      final dish = meal(
        'Eier Benedict',
        source: MealSourceEntity.fdc,
        code: 'benedict',
        portions: 3,
        servingQuantity: 200,
        machineTranslatedName: true,
      );

      expect(
        rankForResolution([dish, lidl], 'Eier', counted: true).first.name,
        'Eier',
      );
    });

    test('a bare backend record is not penalised twice', () {
      // `noPortionsPenalty` already speaks for it; the count rule is for
      // the records that one does not reach.
      final bare = meal('Vollkornbrot', source: MealSourceEntity.fdc);

      expect(cannotHonourCount(bare), isFalse);
      expect(
        rankScoreForResolution(bare, 'Vollkornbrot', counted: true),
        scoreMealForResolution(bare, 'Vollkornbrot'),
      );
    });

    test('the penalty moves the order, not the confidence', () {
      expect(scoreMealForResolution(lidl, 'Eier'), 1.0);
      expect(
        rankScoreForResolution(lidl, 'Eier', counted: true),
        closeTo(1.0 - noPortionsPenalty, 1e-9),
      );
    });
  });
}
