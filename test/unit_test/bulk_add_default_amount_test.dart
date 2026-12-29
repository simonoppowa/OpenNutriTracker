import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_portion_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/bulk_add_bloc.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/meal_detail/util/meal_quantity_converter.dart';

import 'bulk_add_bloc_test.dart'
    show blocWith, blocWithModelReply, meal, parse, rowAfter;

/// An amount with the unit the row really uses, which is not always the one
/// it was given: a unit the food does not offer is logged as g/ml.
typedef Shown = (String amount, String unit);

Shown shownOn(BulkAddRow row) => (row.amountText, row.effectiveUnit);

/// What the row writes to the diary, in g or ml.
double baseOf(BulkAddRow row) => convertQuantityToBaseUnit(
  double.parse(row.amountText),
  row.effectiveUnit,
  row.meal!,
);

typedef Case = ({
  String what,
  MealEntity Function(String name) food,
  Shown metric,
  Shown imperial,
  Shown twoMetric,
  Shown twoImperial,

  /// Whether "2 of it" can be counted; held back for the user if not.
  bool counts,
});

/// Every shape of serving data a food can carry. The amount and the unit
/// are picked by two functions, and each row here is a pair they must agree
/// on: a "1" meant as an ounce once landed next to "g/ml".
final cases = <Case>[
  (
    what: 'no serving data',
    food: (n) => meal(n),
    metric: ('100', 'g/ml'),
    imperial: ('1', 'oz'),
    twoMetric: ('2', 'g/ml'),
    twoImperial: ('2', 'oz'),
    counts: false,
  ),
  (
    what: 'no serving data, solid',
    food: (n) => meal(n, mealUnit: 'g'),
    metric: ('100', 'g/ml'),
    imperial: ('1', 'oz'),
    twoMetric: ('2', 'g/ml'),
    twoImperial: ('2', 'oz'),
    counts: false,
  ),
  (
    what: 'no serving data, liquid',
    food: (n) => meal(n, mealUnit: 'ml'),
    metric: ('100', 'g/ml'),
    imperial: ('1', 'fl.oz'),
    twoMetric: ('2', 'g/ml'),
    twoImperial: ('2', 'fl.oz'),
    counts: false,
  ),
  (
    what: 'empty serving text, as food Quick Add stores it',
    food: (n) => meal(
      n,
      mealUnit: 'gml',
      servingUnit: 'gml',
      servingSize: '',
      source: MealSourceEntity.custom,
    ),
    metric: ('100', 'g/ml'),
    imperial: ('1', 'oz'),
    twoMetric: ('2', 'g/ml'),
    twoImperial: ('2', 'oz'),
    counts: false,
  ),
  (
    what: 'serving text without a unit',
    food: (n) => meal(n, servingSize: '1 egg'),
    metric: ('100', 'g/ml'),
    imperial: ('1', 'oz'),
    twoMetric: ('2', 'g/ml'),
    twoImperial: ('2', 'oz'),
    counts: false,
  ),
  (
    what: 'serving text only, solid',
    food: (n) =>
        meal(n, mealUnit: 'g', servingUnit: 'g', servingSize: '1 slice (30 g)'),
    metric: ('100', 'g'),
    imperial: ('1', 'oz'),
    twoMetric: ('2', 'g'),
    twoImperial: ('2', 'oz'),
    counts: false,
  ),
  (
    what: 'serving text only, liquid',
    food: (n) =>
        meal(n, mealUnit: 'ml', servingUnit: 'ml', servingSize: '1 can'),
    metric: ('100', 'ml'),
    imperial: ('1', 'fl.oz'),
    twoMetric: ('2', 'ml'),
    twoImperial: ('2', 'fl.oz'),
    counts: false,
  ),
  (
    what: 'serving text only, in ounces',
    food: (n) => meal(n, mealUnit: 'oz', servingUnit: 'oz', servingSize: 'oz'),
    metric: ('100', 'g/ml'),
    imperial: ('1', 'oz'),
    twoMetric: ('2', 'g/ml'),
    twoImperial: ('2', 'oz'),
    counts: false,
  ),
  (
    what: 'numeric serving, solid',
    food: (n) => meal(n, mealUnit: 'g', servingQuantity: 30, servingUnit: 'g'),
    metric: ('30', 'g'),
    imperial: ('30', 'g'),
    twoMetric: ('2', 'serving'),
    twoImperial: ('2', 'serving'),
    counts: true,
  ),
  (
    what: 'numeric serving, liquid',
    food: (n) => meal(
      n,
      mealUnit: 'ml',
      servingQuantity: 330,
      servingUnit: 'ml',
      servingSize: '1 can (330 ml)',
    ),
    metric: ('330', 'ml'),
    imperial: ('330', 'ml'),
    twoMetric: ('2', 'serving'),
    twoImperial: ('2', 'serving'),
    counts: true,
  ),
  (
    what: 'numeric serving without a unit',
    food: (n) => meal(n, servingQuantity: 125),
    metric: ('125', 'g/ml'),
    imperial: ('125', 'g/ml'),
    twoMetric: ('2', 'serving'),
    twoImperial: ('2', 'serving'),
    counts: true,
  ),
  (
    what: 'counted in servings (#1751)',
    food: (n) => meal(n, source: MealSourceEntity.custom).asCountedInServings(),
    metric: ('1', 'serving'),
    imperial: ('1', 'serving'),
    twoMetric: ('2', 'serving'),
    twoImperial: ('2', 'serving'),
    counts: true,
  ),
];

void main() {
  for (final c in cases) {
    for (final imperial in [false, true]) {
      final system = imperial ? 'imperial' : 'metric';

      test('${c.what}, no amount, $system', () async {
        final bloc = blocWith({
          'soup': [c.food('Soup')],
        });

        final row = (await parse(bloc, 'soup', imperial: imperial)).rows.single;

        expect(shownOn(row), imperial ? c.imperial : c.metric);
        expect(row.willBeLogged, isTrue);
        // The bug in numbers: one gram instead of one ounce.
        expect(baseOf(row), greaterThan(28));
      });

      test('${c.what}, a count, $system', () async {
        final bloc = blocWith({
          'soup': [c.food('Soup')],
        });

        final row = (await parse(
          bloc,
          '2 soup',
          imperial: imperial,
        )).rows.single;

        expect(shownOn(row), imperial ? c.twoImperial : c.twoMetric);
        expect(row.amountNeedsCheck, !c.counts);
        expect(row.willBeLogged, c.counts);
      });

      test('${c.what}, picked instead of another food, $system', () async {
        // Both starting points: one whose own default is the flat amount,
        // one whose default is its serving.
        for (final before in [
          meal('Soup'),
          meal('Soup', mealUnit: 'g', servingQuantity: 250, servingUnit: 'g'),
        ]) {
          final bloc = blocWith({
            'soup': [before, c.food('Soup, a long way off the query')],
          });
          final first = (await parse(
            bloc,
            'soup',
            imperial: imperial,
          )).rows.single;
          // The ranker may put the user's own food first. Then go there and
          // back, so the food is always reached by a switch.
          final wanted = first.resolved.candidates.indexWhere(
            (m) => m.name != 'Soup',
          );
          if (first.selectedIndex == wanted) {
            await rowAfter(bloc, ChangeRowCandidateEvent(0, 1 - wanted));
          }

          final row = await rowAfter(bloc, ChangeRowCandidateEvent(0, wanted));

          expect(row.meal!.name, isNot('Soup'));
          expect(shownOn(row), imperial ? c.imperial : c.metric);
        }
      });
    }
  }

  test('a stated amount and unit are kept in imperial', () async {
    final bloc = blocWith({
      'soup': [meal('Soup', servingUnit: 'gml', servingSize: '')],
    });

    final row = (await parse(bloc, '150g soup', imperial: true)).rows.single;

    expect(shownOn(row), ('150', 'g'));
    expect(row.willBeLogged, isTrue);
  });

  group('a typed amount stays in ounces when the food is switched', () {
    /// [text] on `Soup`, then an amount of 8, then the other food.
    Future<BulkAddRow> typedThenSwitched(
      String text,
      String? from,
      String? to, {
      String? pickUnit,
    }) async {
      final bloc = blocWith({
        'soup': [
          meal('Soup', mealUnit: from),
          meal('Soup, a long way off the query', mealUnit: to),
        ],
      });
      final first = (await parse(bloc, text, imperial: true)).rows.single;
      expect(first.meal!.name, 'Soup');
      if (pickUnit != null) {
        await rowAfter(bloc, ChangeRowUnitEvent(0, pickUnit));
      }
      await rowAfter(bloc, const ChangeRowAmountEvent(0, '8'));
      return rowAfter(
        bloc,
        ChangeRowCandidateEvent(0, 1 - first.selectedIndex),
      );
    }

    test('from a solid to a drink', () async {
      final row = await typedThenSwitched('soup', 'g', 'ml');
      expect(shownOn(row), ('8', 'fl.oz'));
      expect(row.amountEditedByUser, isTrue);
    });

    test('from a drink to a solid', () async {
      final row = await typedThenSwitched('soup', 'ml', 'g');
      expect(shownOn(row), ('8', 'oz'));
    });

    test('a picked gram is no ounce', () async {
      final row = await typedThenSwitched('soup', 'g', 'ml', pickUnit: 'g');
      expect(shownOn(row), ('8', 'g/ml'));
    });

    test('an ounce picked over the unit in the text', () async {
      final row = await typedThenSwitched(
        '150g soup',
        'g',
        'ml',
        pickUnit: 'oz',
      );
      expect(shownOn(row), ('8', 'fl.oz'));
      expect(row.willBeLogged, isTrue);
    });

    test('an ounce the user stated is still held back', () async {
      final row = await typedThenSwitched('4oz soup', 'g', 'ml');
      expect(row.unit, 'oz');
      expect(row.willBeLogged, isFalse);
    });
  });

  test('a food with portions but no serving weight starts at 1 oz', () async {
    final bloc = blocWith({
      'soup': [
        meal(
          'Soup',
          mealUnit: 'g',
          servingUnit: 'g',
          servingSize: '1 cup',
          portions: const [
            MealPortionEntity(
              label: '1 cup',
              gramWeight: 240,
              localized: false,
            ),
          ],
        ),
      ],
    });

    final row = (await parse(bloc, 'soup', imperial: true)).rows.single;

    expect(shownOn(row), ('1', 'oz'));
  });

  test('an unconfirmed weight on a drink is still held back', () async {
    final bloc = blocWithModelReply(
      {
        'milk': [
          meal('Milk', mealUnit: 'ml', servingUnit: 'ml', servingSize: ''),
        ],
      },
      validateParsedMealItems(const [
        ParsedMealItem(query: 'milk', quantity: 2, unit: 'kg'),
      ], statedIn: 'two kg milk').items,
    );

    final row = (await parse(bloc, 'two kg milk', imperial: true)).rows.single;

    expect(row.resolved.parsed.unitUnconfirmed, isTrue);
    expect(shownOn(row), ('2', 'fl.oz'));
    expect(row.willBeLogged, isFalse);
  });

  test('a food nothing was found for has the flat amount', () async {
    final bloc = blocWith({});

    final metric = (await parse(bloc, 'soup')).rows.single;
    final imperial = (await parse(
      blocWith({}),
      'soup',
      imperial: true,
    )).rows.single;

    expect((metric.amountText, metric.unit), ('100', 'g/ml'));
    expect((imperial.amountText, imperial.unit), ('1', 'oz'));
  });
}
