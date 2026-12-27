import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/data/data_sources/sp_food_data_source.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_food_dto.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_portion_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/meal_relevance_ranker.dart';
import 'package:opennutritracker/features/add_meal/util/resolver_relevance.dart';

import '../fixture/backend_pool_fixtures.dart';

/// The generic record of a family against a variant that beats it by a
/// letter or by its title (#1231).
///
/// Recorded from the live backend on 2026-09-18 (the measurement on
/// `research/portion-measurement-post-fix`, and the issue): the two picks
/// that were wrong with their portion counts, "Coffee, brewed" with 7,
/// "Coffee, Cuban" with 2, "Salmon salad" with 1, and the names of the
/// survey's salmon records. The full hundred-row pools were not recorded,
/// so the other portion counts, and every German name but the two wrong
/// picks, are stand-ins.
typedef _Row = (String name, int portions);

const _coffee = <_Row>[
  ('Coffee, Cuban', 2),
  ('Coffee, Latte', 5),
  ('Coffee, brewed', 7),
  ('Coffee, Turkish', 2),
  ('Coffee, espresso', 2),
  ('Coffee, macchiato', 2),
  ('Coffee, NS as to type', 7),
  ('Coffee, Latte, nonfat', 5),
  ('Coffee, brewed, decaffeinated', 7),
  ('Coffee, NS as to brewed or instant', 7),
  ('Coffee, Latte, with non-dairy milk', 5),
  ('Coffee, Cafe Mocha, with non-dairy milk', 5),
  ('Coffee creamer, NFS', 3),
];

const _kaffee = <_Row>[
  ('Kaffee, Latte', 5),
  ('Kaffee, gebrüht', 7),
  ('Kaffee, türkisch', 2),
  ('Kaffee, Espresso', 2),
  ('Kaffee, kubanisch', 2),
  ('Kaffee, Macchiato', 2),
  ('Kaffee, Latte, mit pflanzlicher Milch', 5),
  ('Kaffee, Cappuccino, mit pflanzlicher Milch', 5),
];

const _cannedSalmon = 'Salmon, sockeye, canned, total can contents';
const _cannedLachs = 'Lachs, Rotlachs, in Dosen, Gesamtinhalt der Dose';

const _salmon = <_Row>[
  ('Salmon salad', 1),
  ('Lomi salmon', 1),
  ('Fish, salmon, raw', 3),
  ('Fish, salmon, NFS', 3),
  ('Fish, salmon, canned', 4),
  (_cannedSalmon, 0),
  ('Salmon, sockeye, canned, drained solids, without skin and bones', 0),
];

const _lachs = <_Row>[
  ('Lachssalat', 1),
  ('Fisch, Lachs, roh', 3),
  ('Fisch, Lachs, NFS', 3),
  ('Fisch, Lachs, aus der Dose', 4),
  (_cannedLachs, 0),
];

MealEntity _withPortions(MealEntity meal, int count) => meal.withPortions([
  for (var i = 0; i < count; i++)
    MealPortionEntity(label: '1 portion $i', gramWeight: 100, localized: false),
]);

/// [rows] as the resolver is handed them: through the data source's cut,
/// then as entities. [german] sends them down the translation path,
/// [flagged] false is a backend that does not send `has_portion`, and
/// [cut] false is every row the backend answered with.
List<MealEntity> _page(
  List<_Row> rows,
  String query, {
  bool german = false,
  bool flagged = true,
  bool cut = true,
}) {
  final all = [for (var i = 0; i < rows.length; i++) i];
  final ids = !cut
      ? all
      : german
      ? _translationCut(rows, query, flagged: flagged)
      : _englishCut(rows, query, flagged: flagged);
  return [
    for (final id in ids)
      _withPortions(
        MealEntity.fromSpFood(
          SpFoodDTO(
              foodId: id,
              source: rows[id].$2 > 0 ? 'fdc_survey' : 'fdc_sr_legacy',
              sourceCode: '$id',
              name: german ? 'English name' : rows[id].$1,
            )
            ..localizedName = german ? rows[id].$1 : null
            ..localizedNameIsMachineTranslated = german,
        ),
        rows[id].$2,
      ),
  ];
}

List<int> _englishCut(
  List<_Row> rows,
  String query, {
  bool flagged = true,
  bool forResolution = true,
}) => [
  for (final dto in rankAndTruncateFoodsByName(
    [
      for (final (i, (name, count)) in rows.indexed)
        SpFoodDTO.fromJson({
          ...SpFoodDTO(
            foodId: i,
            source: count > 0 ? 'fdc_survey' : 'fdc_sr_legacy',
            sourceCode: '$i',
            name: name,
          ).toJson(),
          SPConst.foodHasPortion: flagged ? count > 0 : null,
        }),
    ],
    query,
    forResolution: forResolution,
  ))
    dto.foodId!,
];

List<int> _translationCut(
  List<_Row> rows,
  String query, {
  bool flagged = true,
  bool forResolution = true,
}) => [
  for (final row in rankAndTruncateTranslationRows(
    [
      for (final (i, (name, count)) in rows.indexed)
        {
          SPConst.translationFoodId: i,
          SPConst.translationDescription: name,
          SPConst.translationSource: SPConst.translationSourceMachine,
          if (flagged) SPConst.translationHasPortion: count > 0,
        },
    ],
    query,
    forResolution: forResolution,
  ))
    row[SPConst.translationFoodId] as int,
];

List<String?> _resolve(
  String query,
  List<_Row> rows, {
  bool german = false,
  bool counted = false,
  bool flagged = true,
  bool cut = true,
}) => [
  for (final meal in rankForResolution(
    mergeAndRankMeals(
      const [],
      _page(rows, query, german: german, flagged: flagged, cut: cut),
      query,
    ),
    query,
    counted: counted,
  ))
    meal.name,
];

void main() {
  group('a variant shorter by a letter or two', () {
    test('coffee is the brewed one, whatever order the pool arrives in', () {
      expect(_resolve('coffee', _coffee).first, 'Coffee, brewed');
      expect(
        _resolve('coffee', _coffee.reversed.toList()).first,
        'Coffee, brewed',
      );
      expect(
        _resolve('coffee', _coffee, counted: true).first,
        'Coffee, brewed',
      );
    });

    test('Kaffee is the brewed one', () {
      expect(
        _resolve('Kaffee', _kaffee, german: true).first,
        'Kaffee, gebrüht',
      );
    });

    test('a query that names the variant still gets the variant', () {
      expect(_resolve('latte', _coffee).first, 'Coffee, Latte');
      expect(_resolve('coffee latte', _coffee).first, 'Coffee, Latte');
      expect(_resolve('cuban coffee', _coffee).first, 'Coffee, Cuban');
      expect(_resolve('Latte', _kaffee, german: true).first, 'Kaffee, Latte');
      expect(
        _resolve('Kaffee Latte', _kaffee, german: true).first,
        'Kaffee, Latte',
      );
    });

    test('NFS keeps its place over a sibling with more portions', () {
      // Both within two letters of the shortest; the counts are the live
      // muffin pool's.
      expect(
        _resolve('muffin', const [
          ('Muffin, fruit', 7),
          ('Muffin, NFS', 5),
        ]).first,
        'Muffin, NFS',
      );
    });

    test('three letters is a longer name, whatever it carries', () {
      expect(
        _resolve('tea', const [('Tea, aaa', 1), ('Tea, aaabbb', 11)]).first,
        'Tea, aaa',
      );
      expect(
        _resolve('tea', const [('Tea, aaa', 1), ('Tea, aaabb', 11)]).first,
        'Tea, aaabb',
      );
      // The recorded pair the window must not reach: bottled iced tea has
      // more than twice the portions and is four letters longer.
      expect(
        _resolve('green tea', const [
          ('Tea, iced, bottled, green', 11),
          ('Tea, hot, leaf, green', 5),
        ]).first,
        'Tea, hot, leaf, green',
      );
    });

    test('raw keeps its place over a sibling with more portions', () {
      // Two letters shorter than "baked" and "dried", so without a place of
      // its own the plain food lost to whichever is counted in more ways.
      const apple = [
        ('Apple, baked', 7),
        ('Apple, dried', 5),
        ('Apple, raw', 2),
      ];
      const apfel = [('Apfel, Mus', 7), ('Apfel, roh', 2)];
      for (final flagged in [true, false]) {
        expect(_resolve('apple', apple, flagged: flagged).first, 'Apple, raw');
        expect(
          _resolve('Apfel', apfel, german: true, flagged: flagged).first,
          'Apfel, roh',
        );
      }
      // NFS is still ahead of it, and raw behind another word is a variant.
      expect(
        _resolve('beef', const [('Beef, raw', 9), ('Beef, NFS', 2)]).first,
        'Beef, NFS',
      );
      expect(
        _resolve('kale', const [
          ('Kale, aa raw', 2),
          ('Kale, cooked', 5),
        ]).first,
        'Kale, cooked',
      );
    });

    test('two characters are a word in Chinese, not a letter or two', () {
      expect(
        _resolve('土豆', const [
          ('土豆, 炸薯条', 7),
          ('土豆, 烤的', 4),
        ], german: true).first,
        '土豆, 烤的',
      );
    });

    test('siblings with no portions at all fall back to the shortest', () {
      expect(
        _resolve('coffee', const [('Coffee, brewed', 0), ('Coffee, Latte', 0)]),
        ['Coffee, Latte', 'Coffee, brewed'],
      );
    });

    test('Open Food Facts names are still ordered by their full length', () {
      MealEntity off(String name) => MealEntity(
        code: name,
        name: name,
        url: null,
        mealQuantity: null,
        mealUnit: null,
        servingQuantity: null,
        servingUnit: null,
        servingSize: null,
        nutriments: _page(_coffee, 'coffee').first.nutriments,
        source: MealSourceEntity.off,
      );
      final ranked = rankForResolution([
        off('Coffee nfs'),
        off('Coffee ab'),
        ..._page(_coffee, 'coffee'),
        off('Coffee'),
      ], 'coffee');

      // An exact product name still leads, and the family behind it is
      // ordered as it is without the product.
      expect(ranked[0].name, 'Coffee');
      expect(ranked[1].name, 'Coffee, brewed');
      final products = [
        for (final meal in ranked)
          if (meal.source == MealSourceEntity.off) meal.name,
      ];
      expect(products, ['Coffee', 'Coffee ab', 'Coffee nfs']);
    });
  });

  group('an exact title that cannot scale an amount', () {
    test('salmon is the plain fish, not the can', () {
      final names = _resolve('salmon', _salmon);

      expect(names.first, 'Fish, salmon, NFS');
      // The can stays one tap away, and nothing is listed twice.
      expect(names, contains(_cannedSalmon));
      expect(names, hasLength(_salmon.length));
      expect(names.toSet(), hasLength(_salmon.length));
    });

    test('Lachs is the plain fish, not the can', () {
      final names = _resolve('Lachs', _lachs, german: true);

      expect(names.first, 'Fisch, Lachs, NFS');
      expect(names, contains(_cannedLachs));
    });

    test('the plural finds the plain fish too', () {
      // "2 kleine Lachse"; the query need not be the title letter for
      // letter, but both records have to be the same food.
      for (final flagged in [true, false]) {
        expect(
          _resolve('Lachse', _lachs, german: true, flagged: flagged).first,
          'Fisch, Lachs, NFS',
        );
        expect(
          _resolve(
            'Lachse',
            [
              for (var i = 10; i < 30; i++) ('Lachs, in Dosen, Marke $i', 0),
              ('Fisch, Lachs, NFS', 3),
            ],
            german: true,
            flagged: flagged,
          ).first,
          'Fisch, Lachs, NFS',
        );
      }
      expect(
        _resolve('Lachse', const [
          (_cannedLachs, 0),
          ('Fisch, Lachsforelle, NFS', 3),
        ], german: true).first,
        _cannedLachs,
      );
      expect(
        _resolve('canned salmon', const [
          (_cannedSalmon, 0),
          ('Fish, salmon, NFS', 3),
        ]).first,
        _cannedSalmon,
      );
    });

    test('the pick is settled, not flagged as a guess', () {
      for (final (query, rows, german) in [
        ('salmon', _salmon, false),
        ('Lachs', _lachs, true),
      ]) {
        final first = rankForResolution(
          _page(rows, query, german: german),
          query,
        ).first;
        expect(
          scoreMealForResolution(first, query),
          greaterThanOrEqualTo(kResolutionConfidenceFloor),
        );
      }
    });

    test('a query that names the variant still gets the variant', () {
      expect(
        _resolve('canned salmon', _salmon).first,
        startsWith('Salmon, sockeye, canned'),
      );
      expect(_resolve('salmon salad', _salmon).first, 'Salmon salad');
    });

    test('nothing to scale an amount with anywhere leaves the title first', () {
      expect(
        _resolve('salmon', const [
          (_cannedSalmon, 0),
          ('Fish, salmon, NFS', 0),
          ('Fish, salmon, raw', 0),
        ]).first,
        _cannedSalmon,
      );
    });

    test('a failed portion lookup is not read as no portions', () {
      final page = [
        for (final meal in _page(_salmon, 'salmon'))
          meal.portions.isEmpty ? meal.withPortionsUnavailable() : meal,
      ];
      expect(rankForResolution(page, 'salmon').first.name, _cannedSalmon);
    });

    test('a food that is a flavour of many dishes is left alone', () {
      const dark = 'Chocolate, dark, 45- 59% cacao solids';
      expect(
        _resolve('chocolate', const [
          ('Muffin, chocolate', 5),
          ('Cookie, chocolate, NFS', 4),
          (dark, 0),
        ]).first,
        dark,
      );
    });

    test('a dish named after the food does not beat its plain record', () {
      expect(
        _resolve('rhubarb', const [
          ('Pie, rhubarb', 4),
          ('Rhubarb, raw', 0),
          ('Rhubarb, frozen, cooked, with sugar', 0),
        ]).first,
        'Rhubarb, raw',
      );
    });

    test('a title that can scale the amount keeps its place', () {
      expect(
        _resolve('salmon', const [
          ('Salmon, smoked, sliced, in oil', 2),
          ('Fish, salmon, NFS', 3),
        ]).first,
        'Salmon, smoked, sliced, in oil',
      );
    });
  });

  group('a dish named after the food', () {
    test('does not stand in for it when the plain record is missing', () {
      // The review of #1731: without "Rhubarb, raw" in the list the pie had
      // the fewer words.
      for (final (query, food, dish) in const [
        ('rhubarb', 'Rhubarb, frozen, uncooked', 'Pie, rhubarb'),
        ('cranberry', 'Cranberry, dried, sweetened', 'Muffin, cranberry'),
        ('leek', 'Leek, frozen, cut, unprepared', 'Soup, leek, NFS'),
      ]) {
        expect(_resolve(query, [(dish, 5), (food, 0)]).first, food);
      }
    });

    test('does not displace the plain record of a fish either', () {
      // A second heading says nothing against "Fish, salmon, NFS".
      expect(
        _resolve('salmon', const [
          ..._salmon,
          ('Soup, salmon', 9),
          ('Sushi, salmon, NFS', 9),
        ]).first,
        'Fish, salmon, NFS',
      );
    });

    test('and the plain fish does not displace a record as plain', () {
      expect(
        _resolve('salmon', const [
          ('Salmon, raw', 0),
          ('Fish, salmon, NFS', 3),
        ]).first,
        'Salmon, raw',
      );
    });

    test('nor does a fish record that is not the plain one', () {
      expect(
        _resolve('salmon', const [
          (_cannedSalmon, 0),
          ('Fish, salmon, canned', 4),
          ('Fish, salmon, smoked, NFS', 4),
        ]).first,
        _cannedSalmon,
      );
    });
  });

  group('the page holds what the resolver picks from the whole pool', () {
    // Each list is longer than the page, and the record the resolver wants
    // is behind twenty others for a cut that goes by the exact length.
    final coffee = <_Row>[
      for (var i = 10; i < 30; i++) ('Coffee, a${i}x', 2),
      ('Coffee, brewed', 7),
    ];
    final kaffee = <_Row>[
      for (var i = 10; i < 30; i++) ('Kaffee, a${i}xy', 2),
      ('Kaffee, gebrüht', 7),
    ];
    final salmon = <_Row>[
      for (var i = 10; i < 30; i++) ('Salmon, canned, brand $i', 0),
      ('Fish, salmon, NFS', 3),
    ];
    final chocolate = <_Row>[
      for (var i = 10; i < 29; i++) ('Chocolate, dark, $i% cacao solids', 0),
      ('Muffin, chocolate', 5),
      ('Cookie, chocolate, NFS', 4),
    ];

    test('brewed coffee behind twenty shorter siblings', () {
      for (final flagged in [true, false]) {
        expect(
          _resolve('coffee', coffee, flagged: flagged).first,
          'Coffee, brewed',
          reason: 'has_portion sent: $flagged',
        );
        expect(
          _resolve('Kaffee', kaffee, german: true, flagged: flagged).first,
          'Kaffee, gebrüht',
          reason: 'has_portion sent: $flagged',
        );
      }
    });

    test('the plain fish behind twenty cans', () {
      for (final flagged in [true, false]) {
        expect(
          _resolve('salmon', salmon, flagged: flagged).first,
          'Fish, salmon, NFS',
          reason: 'has_portion sent: $flagged',
        );
      }
    });

    test('chocolate is chocolate, whichever dishes the cut drops', () {
      for (final flagged in [true, false]) {
        expect(
          _resolve('chocolate', chocolate, flagged: flagged).first,
          startsWith('Chocolate, dark'),
          reason: 'has_portion sent: $flagged',
        );
      }
      expect(
        _resolve('chocolate', [...chocolate]..removeAt(19)).first,
        startsWith('Chocolate, dark'),
      );
    });

    test('and no more than that: the page is twenty otherwise', () {
      expect(
        _englishCut([
          for (var i = 10; i < 50; i++) ('Coffee, ${'a' * i}', 2),
        ], 'coffee'),
        hasLength(SPConst.maxNumberOfItems),
      );
      // Nothing to count, so nothing the cut could not see.
      expect(
        _englishCut([for (final (name, _) in coffee) (name, 0)], 'coffee'),
        hasLength(SPConst.maxNumberOfItems),
      );
    });

    test('the Food tab keeps its twenty shortest', () {
      final twenty = [for (var i = 0; i < 20; i++) i];
      expect(_englishCut(coffee, 'coffee', forResolution: false), twenty);
      expect(_englishCut(salmon, 'salmon', forResolution: false), twenty);
      expect(_translationCut(kaffee, 'Kaffee', forResolution: false), twenty);
    });

    test('on random pools', () {
      // One large family, so that more than twenty of it can be within two
      // letters of its shortest, among records that only mention the query.
      const headings = ['Salmon', 'Salmon', 'Salmon', 'Fish', 'Soup'];
      const words = ['salmon', 'salmon', 'raw', 'NFS'];
      final random = Random(1231);
      T pick<T>(List<T> from) => from[random.nextInt(from.length)];
      String letters() => String.fromCharCodes(
        List.generate(3 + random.nextInt(4), (_) => 97 + random.nextInt(3)),
      );
      for (var round = 0; round < 3000; round++) {
        // Every third pool is one where nothing titled as the query has a
        // portion, which is where the plain fish record comes in.
        final bareTitle = round % 3 == 0;
        _Row row() {
          final heading = pick(headings);
          final bare =
              bareTitle && heading == 'Salmon' || random.nextInt(4) == 0;
          return (
            [
              heading,
              if (random.nextInt(4) == 0) pick(words),
              letters(),
            ].join(', '),
            bare ? 0 : 1 + random.nextInt(60),
          );
        }

        final rows = <_Row>[
          ...List.generate(21 + random.nextInt(80), (_) => row()),
          if (random.nextBool()) ('Fish, salmon, NFS', random.nextInt(4)),
        ];
        final whole = rankForResolution(
          _page(rows, 'salmon', cut: false),
          'salmon',
        ).first;
        final page = rankForResolution(_page(rows, 'salmon'), 'salmon').first;
        // Two rows may share a name and a count, and either is the pick.
        expect(
          (page.name, page.portions.length),
          (whole.name, whole.portions.length),
          reason: '$rows',
        );
      }
    });

    test('on the recorded pools', () {
      for (final (query, pool, portions) in [
        (
          'potato',
          BackendPoolFixtures.potato,
          BackendPoolFixtures.potatoPortions,
        ),
        ('bread', BackendPoolFixtures.bread, BackendPoolFixtures.breadPortions),
        (
          'chicken breast',
          BackendPoolFixtures.chickenBreast,
          BackendPoolFixtures.chickenBreastPortions,
        ),
        ('egg', BackendPoolFixtures.egg, BackendPoolFixtures.eggPortions),
        ('eggs', BackendPoolFixtures.eggs, BackendPoolFixtures.eggsPortions),
        ('milk', BackendPoolFixtures.milk, BackendPoolFixtures.milkPortions),
        ('apple', BackendPoolFixtures.apple, BackendPoolFixtures.applePortions),
        (
          'orange juice',
          BackendPoolFixtures.orangeJuice,
          BackendPoolFixtures.orangeJuicePortions,
        ),
        ('rice', BackendPoolFixtures.rice, BackendPoolFixtures.ricePortions),
        (
          'carrots',
          BackendPoolFixtures.carrots,
          BackendPoolFixtures.carrotsPortions,
        ),
        (
          'muffins',
          BackendPoolFixtures.muffins,
          BackendPoolFixtures.muffinsPortions,
        ),
      ]) {
        final rows = <_Row>[
          for (final dto in pool) (dto.name!, portions[dto.foodId]!),
        ];
        expect(
          _resolve(query, rows).first,
          _resolve(query, rows, cut: false).first,
          reason: query,
        );
      }
    });
  });

  test('a single candidate is returned as it is', () {
    for (final row in <_Row>[
      ('Coffee, Latte', 5),
      (_cannedSalmon, 0),
      ('Fish, salmon, NFS', 3),
    ]) {
      expect(_resolve('salmon', [row]), [row.$1]);
      expect(_resolve('coffee', [row]), [row.$1]);
    }
    expect(rankForResolution(const [], 'salmon'), isEmpty);
    expect(rankForResolution(_page(_salmon, 'salmon'), ''), hasLength(7));
  });
}
