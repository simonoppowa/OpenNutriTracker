// #1326: a plain food search listed every Open Food Facts product with the
// same one-word name above the generic food the reader was looking for.
//
// The product names and brands are what Open Food Facts answered for each
// word on 2026-12-28, in the order `ProductsRepository` puts them, cut to
// a few. The generic names are backend records: the English ones and "Milch"
// and "Kartoffel" from `backend_pool_fixtures.dart`, the Italian ones from
// the names the backend is being given, the rest written the way FDC and
// BLS write them.
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/util/meal_relevance_ranker.dart';

var _nextCode = 0;

MealEntity _meal(
  String name, {
  MealSourceEntity source = MealSourceEntity.off,
  String? brands,
  bool machine = false,
  bool detailed = false,
}) => MealEntity(
  code: '${_nextCode++}',
  name: name,
  brands: brands,
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity.empty(),
  source: source,
  machineTranslatedName: machine,
  detailed: detailed,
);

MealEntity _generic(String name, {bool machine = false}) =>
    _meal(name, source: MealSourceEntity.fdc, machine: machine);

MealEntity _product(String name, [String? brands]) =>
    _meal(name, brands: brands);

/// The merged list as the All tab shows it.
List<MealEntity> _allTab(
  List<MealEntity> products,
  List<MealEntity> generics,
  String query, {
  Set<String> recentlyLogged = const {},
}) => mergeAndRankMeals(
  products,
  generics,
  query,
  recentlyLogged: recentlyLogged,
  genericFirst: true,
);

/// A search word, the products and the generic foods found for it, and
/// whether the generic names are machine translations.
typedef _Staple = ({
  String query,
  List<(String, String?)> products,
  List<String> generics,
  bool machine,
});

const _english = <_Staple>[
  (
    query: 'tomato',
    products: [
      ('Tomato ketchup, tomato', 'heinz'),
      ('Tomato Puree, Tomato', 'Divella'),
    ],
    generics: ['Tomato raw'],
    machine: false,
  ),
  (
    query: 'egg',
    products: [('Egg', 'marks-spencers'), ('egg', 'lucerne')],
    generics: ['Egg, creamed', 'Egg, whole, raw'],
    machine: false,
  ),
  (
    query: 'bread',
    products: [('bread', "D'Italiano"), ('Bread', 'Kroger'), ('Bread', null)],
    generics: ['Bread, rye', 'Bread, white'],
    machine: false,
  ),
  (
    query: 'milk',
    products: [('Milk', 'food-lion'), ('Milk', null), ('Milk', 'Jewel')],
    generics: ['Milk, NFS', 'Milk, whole'],
    machine: false,
  ),
  (
    query: 'rice',
    products: [('Rice', 'rice'), ('RICE', 'kokuho-rose'), ('Rice', null)],
    generics: ['Rice, fried, NFS', 'Rice, cooked, NFS'],
    machine: false,
  ),
  (
    query: 'banana',
    products: [('Banana', 'Chiquita'), ('Banana', 'Dole')],
    generics: ['Banana, raw'],
    machine: false,
  ),
  (
    query: 'potato',
    products: [('potato', "Bushman's Inc"), ('potato', null)],
    generics: ['Potato, NFS', 'Potato, baked, NFS'],
    machine: false,
  ),
  (
    query: 'chicken breast',
    products: [('Chicken Breast', 'Hormel'), ('CHICKEN BREAST', 'Kroger')],
    generics: ['Chicken breast, without skin, raw'],
    machine: false,
  ),
  (
    query: 'butter',
    products: [('BUTTER', 'LURPAK'), ('Butter', "Land O'Lakes  Inc.")],
    generics: ['Butter, NFS'],
    machine: false,
  ),
  (
    query: 'apple',
    products: [('Apple', 'LÄRABAR'), ('Apple', 'aldi')],
    generics: ['Apple, raw', 'Apple, dried'],
    machine: false,
  ),
];

const _german = <_Staple>[
  (
    query: 'Tomate',
    products: [('Tomate', 'MERCADONA'), ('Tomate', null)],
    generics: ['Tomate, roh'],
    machine: false,
  ),
  (
    query: 'Ei',
    products: [('Ei', 'lidl'), ('Ei', 'coop')],
    generics: ['Ei, ganz, roh'],
    machine: true,
  ),
  (
    query: 'Brot',
    products: [('Brot', 'Lieken'), ('brot', null), ('Brot', 'ja')],
    generics: ['Brot, weiß', 'Brot, Roggen'],
    machine: true,
  ),
  (
    query: 'Milch',
    products: [('Milch', 'Rewe Bio'), ('Milch', 'k-classic')],
    generics: ['Milch, NFS', 'Milch, fettarm (2 %)'],
    machine: true,
  ),
  (
    query: 'Kartoffel',
    products: [('Kartoffel', 'lidl'), ('Kartoffel', 'spar')],
    generics: ['Kartoffel, NFS', 'Kartoffel, gekocht, NFS'],
    machine: true,
  ),
  (
    query: 'Reis',
    products: [('Reis', 'Bon-Ri'), ('Reis', null)],
    generics: ['Reis, gekocht, NFS'],
    machine: true,
  ),
  (
    query: 'Apfel',
    products: [('Apfel', 'pink-lady'), ('Apfel', 'happy-fruits')],
    generics: ['Apfel, roh'],
    machine: false,
  ),
  (
    query: 'Banane',
    products: [('Banane', 'Banane'), ('Banane', 'beckers-bester')],
    generics: ['Banane, roh'],
    machine: false,
  ),
  (
    query: 'Butter',
    products: [('Butter', 'weihenstephan'), ('Butter', 'Landfein')],
    generics: ['Butter, NFS'],
    machine: true,
  ),
  (
    query: 'Mehl',
    products: [('Mehl', 'schar'), ('Mehl Dinkelvollkornmehl', 'edeka-bio')],
    generics: ['Mehl, Weizen'],
    machine: true,
  ),
];

const _italian = <_Staple>[
  (
    query: 'pomodoro',
    products: [('Pomodoro', 'emma-giordani'), ('Pomodoro', null)],
    generics: ['Pomodoro, crudo'],
    machine: true,
  ),
  (
    query: 'pane',
    products: [('Pane', 'bocado'), ('pane', null), ('Pane', 'prix')],
    generics: ['Pane'],
    machine: true,
  ),
  (
    query: 'latte',
    products: [('Latte', 'nescafe'), ('Latte', 'Eurospin')],
    generics: ['Latte'],
    machine: true,
  ),
  (
    query: 'riso',
    products: [('Riso', 'riso-scotti'), ('Riso', null)],
    generics: ['Riso, cotto'],
    machine: true,
  ),
  (
    query: 'mela',
    products: [('Mela', 'Veloforte'), ('Mela', null)],
    generics: ['Mela, cruda'],
    machine: true,
  ),
  (
    query: 'banana',
    products: [('Banana', 'Chiquita'), ('Banana', 'dieterba')],
    generics: ['Banana, raw'],
    machine: false,
  ),
  (
    query: 'burro',
    products: [('Burro', 'Parmareggio'), ('Burro', 'conad')],
    generics: ['Burro'],
    machine: true,
  ),
];

void main() {
  for (final (language, staples) in [
    ('English', _english),
    ('German', _german),
    ('Italian', _italian),
  ]) {
    group('$language staple, generic food first:', () {
      for (final staple in staples) {
        test(staple.query, () {
          final products = [
            for (final (name, brands) in staple.products)
              _product(name, brands),
          ];
          final generics = [
            for (final name in staple.generics)
              _generic(name, machine: staple.machine),
          ];

          // Both groups keep their own order, and nothing is lost.
          expect(_allTab(products, generics, staple.query), [
            ...generics,
            ...products,
          ]);
        });
      }
    });
  }

  group('a product the search names stays first:', () {
    test('a brand and a food', () {
      final product = _product('Milk Chocolate', 'Milka');
      final generic = _generic('Milk chocolate');

      expect(_allTab([product], [generic], 'milka milk chocolate'), [
        product,
        generic,
      ]);
    });

    test('a brand alone', () {
      final product = _product('Hazelnut spread', 'Nutella');
      final generic = _generic('Hazelnut spread');

      expect(_allTab([product], [generic], 'nutella'), [product, generic]);
    });

    test('a brand that a backend record is filed under', () {
      // SR Legacy files brand foods under the brand, in capitals.
      final product = _product('KFC', 'KFC');
      final branded = _generic('KFC, Fried Chicken, ORIGINAL RECIPE, Breast');

      expect(_allTab([product], [branded], 'kfc'), [product, branded]);
    });

    test('a full product name, over a longer generic name', () {
      final product = _product('Greek Yogurt', 'Fage');
      final titled = _generic('Yogurt, Greek, plain, whole milk');
      final untitled = _generic('Greek yogurt plain');

      expect(_allTab([product], [titled, untitled], 'greek yogurt'), [
        product,
        titled,
        untitled,
      ]);
    });

    test('a product name that a generic food only shares a word with', () {
      final product = _product('Tomato Ketchup', 'heinz');
      final generic = _generic('Tomato, raw');

      expect(_allTab([product], [generic], 'tomato ketchup'), [
        product,
        generic,
      ]);
    });
  });

  test('a generic food with a longer descriptive name leads the products '
      'that fit no better', () {
    // BLS writes no comma, so the whole name is scored: 0.9, as for a
    // product that starts with the word.
    final exact = _product('Apfel', 'pink-lady');
    final tea = _product('Apfel Früchtetee', 'lord-nelson');
    final dried = _generic('Apfel getrocknet');

    expect(_allTab([tea, exact], [dried], 'apfel'), [exact, dried, tea]);
  });

  test('a much looser generic food stays below a closer product', () {
    final product = _product('Uovo', 'Valli del luinese');
    final generic = _generic('Uovo sodo o in camicia', machine: true);

    expect(_allTab([product], [generic], 'uovo'), [product, generic]);
  });

  test('a machine-translated generic name leads a product with its full '
      'record, and follows a name that is no translation', () {
    final product = _meal('Milch', brands: 'Rewe Bio', detailed: true);
    final translated = _generic('Milch, NFS', machine: true);
    final native = _generic('Milch, 3,5 % Fett');

    expect(_allTab([product], [translated, native], 'milch'), [
      native,
      translated,
      product,
    ]);
  });

  test('that holds for longer names too', () {
    // 0.9 for the text either way, 0.93 with the full record and 0.87 for
    // the translation.
    final product = _meal('Pane Pugliese', detailed: true);
    final translated = _generic('Pane bianco', machine: true);

    expect(_allTab([product], [translated], 'pane'), [translated, product]);
  });

  group('one source answering keeps its order by fit:', () {
    test('Open Food Facts only', () {
      final loose = _product('Bread rolls', 'Kroger');
      final first = _product('Bread', 'Kroger');
      final second = _product('Bread', 'h-e-b');

      expect(_allTab([loose, first, second], [], 'bread'), [
        first,
        second,
        loose,
      ]);
    });

    test('the food backend only', () {
      final loose = _generic('Pie, apple');
      final first = _generic('Apple, raw');
      final second = _generic('Apple, dried');

      expect(_allTab([], [loose, first, second], 'apple'), [
        first,
        second,
        loose,
      ]);
    });
  });

  test('an empty query leaves the lists as they came', () {
    final product = _product('Bread', 'Kroger');
    final generic = _generic('Bread, white');

    for (final query in ['', '   ', ',']) {
      expect(_allTab([product], [generic], query), [product, generic]);
    }
  });

  test('own foods and logged foods keep their places and their order', () {
    final own = _meal('My bread', source: MealSourceEntity.custom);
    final loggedProduct = _product('Bread', 'Kroger');
    final loggedGeneric = _generic('Bread, rye');
    final product = _product('Bread', 'h-e-b');
    final generic = _generic('Bread, white');

    expect(
      _allTab(
        [own, loggedProduct, product],
        [own, loggedGeneric, generic],
        'bread',
        recentlyLogged: {
          mealSearchKey(loggedProduct),
          mealSearchKey(loggedGeneric),
        },
      ),
      [own, loggedProduct, loggedGeneric, generic, product],
    );
  });

  test('the resolver, which does not ask for it, gets the order it had', () {
    final product = _product('Bread', 'Kroger');
    final generic = _generic('Bread, white');

    expect(mergeAndRankMeals([product], [generic], 'bread'), [
      product,
      generic,
    ]);
  });
}
