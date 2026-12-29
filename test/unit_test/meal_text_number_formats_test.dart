import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

/// How people write an amount, read by the parser without a model.
void main() {
  List<(String, double?, String?)> read(String line) {
    final result = parseMealText(line);
    expect(result.errors, isEmpty, reason: line);
    return [for (final i in result.items) (i.query, i.quantity, i.unit)];
  }

  void expectAmount(String line, String food, double quantity, String? unit) {
    final item = read(line).single;
    expect(item.$1, food, reason: line);
    expect(item.$2, closeTo(quantity, 0.001), reason: line);
    expect(item.$3, unit, reason: line);
  }

  void reads(String line, String food, double quantity, [String? unit]) => test(
    '"$line" is $quantity ${unit ?? 'of'} $food',
    () => expectAmount(line, food, quantity, unit),
  );

  void isName(String line) =>
      test('"$line" is a name', () => expect(read(line), [(line, null, null)]));

  // One or more names per unit and language, with what one of it is.
  const units = [
    // Grams and millilitres, where three digits are thousands.
    (['g', 'gr', 'gram', 'grams', 'Gramm', 'gramů', 'gramov'], 1, 'g'),
    (['gramów', 'gramm', 'grammi', 'gramos', 'г', 'граммов'], 1, 'g'),
    (['грамів', '克', '公克'], 1, 'g'),
    (['ml', 'millilitres', 'Milliliter', 'mililitre', 'mililitrů'], 1, 'ml'),
    (['mililitrów', 'millilitri', 'mililitros', 'мл'], 1, 'ml'),
    (['миллилитров', 'мілілітрів', '毫升'], 1, 'ml'),
    // Every other unit, where they are decimals.
    (['kg', 'kilos', 'Kilo', 'kila', 'kiló', 'chilo', 'кг', '公斤'], 1000, 'g'),
    (['l', 'Liter', 'litre', 'litry', 'litri', 'litros', 'л', '升'], 1000, 'ml'),
    (['dag', 'deka', 'dek'], 10, 'g'),
    (['etti'], 100, 'g'),
    (['Pfund'], 500, 'g'),
    (['cl', 'Zentiliter', 'centilitri', '厘升'], 10, 'ml'),
    (['dl', 'deci', 'decilitros', 'дл', '分升'], 100, 'ml'),
    (['lb', 'pounds'], 453.59237, 'g'),
    (['oz', 'ounces', 'Unzen', 'uncji', 'унции', '盎司'], 1, 'oz'),
    (['fl oz', 'fl. oz.'], 1, 'fl.oz'),
  ];

  // As typed, and what it is before a gram and before a larger unit.
  const formats = [
    ('2', 2, 2),
    ('1.5', 1.5, 1.5),
    ('1,5', 1.5, 1.5),
    ('1,25', 1.25, 1.25),
    ('0.125', 0.125, 0.125),
    ('0,125', 0.125, 0.125),
    ('1,000', 1000, 1),
    ('1.000', 1000, 1),
    ('1.500', 1500, 1.5),
    ('2,250', 2250, 2.25),
    ('1/2', 0.5, 0.5),
    ('3/4', 0.75, 0.75),
    ('1 1/2', 1.5, 1.5),
    ('½', 0.5, 0.5),
    ('1½', 1.5, 1.5),
    ('1 ½', 1.5, 1.5),
    ('2 x 1,5', 3, 3),
    ('2x1.5', 3, 3),
    ('2 × ½', 1, 1),
    ('2 * 1/2', 1, 1),
    ('2 х 2', 4, 4),
    ('2 x 1,250', 2500, 2.5),
    ('2 x 2 x 1,5', 6, 6),
  ];

  group('every format with every unit, before and after the food', () {
    for (final (names, perUnit, unit) in units) {
      for (final name in names) {
        test(name, () {
          for (final (number, small, large) in formats) {
            final isSmall = perUnit == 1 && (unit == 'g' || unit == 'ml');
            final quantity = (isSmall ? small : large) * perUnit.toDouble();

            expectAmount('$number $name Reis', 'Reis', quantity, unit);
            expectAmount('$number$name Reis', 'Reis', quantity, unit);
            expectAmount('Reis $number $name', 'Reis', quantity, unit);
            expectAmount('Reis $number$name', 'Reis', quantity, unit);
          }
          final each = perUnit.toDouble();
          expectAmount('Reis 2 $name x 3', 'Reis', 6 * each, unit);
          expectAmount('Reis 2$name×3', 'Reis', 6 * each, unit);
        });
      }
    }

    test('without spaces', () {
      for (final (names, perUnit, unit) in units.take(8)) {
        for (final name in names) {
          for (final (number, small, large) in formats) {
            final quantity = (perUnit == 1 ? small : large) * perUnit;

            expectAmount('$number$name米饭', '米饭', quantity.toDouble(), unit);
            expectAmount('バター$number$name', 'バター', quantity.toDouble(), unit);
          }
        }
      }
    });
  });

  group('grouped thousands', () {
    reads('1,000 g flour', 'flour', 1000, 'g');
    reads('1.500 ml water', 'water', 1500, 'ml');
    reads('10.000 g Mehl', 'Mehl', 10000, 'g');
    reads('1.500 kg Mehl', 'Mehl', 1500, 'g');
    reads('0.500 g saffron', 'saffron', 0.5, 'g');

    // Without a gram beside it nothing says which it is: the smaller one.
    reads('1.500 Eier', 'Eier', 1.5);
    reads('1,000 almonds', 'almonds', 1);

    test('are held to the bounds', () {
      expect(parseMealText('15,000 g flour').errors, [
        const QuantityTooLargeError(1, 10000),
      ]);
      expect(parseMealText('-1,000 g flour').errors, [
        const QuantityTooSmallError(1),
      ]);
    });
  });

  group('fractions', () {
    reads('1/2 avocado', 'avocado', 0.5);
    reads('½ avocado', 'avocado', 0.5);
    reads('avocado ½', 'avocado', 0.5);
    reads('avocado 1½', 'avocado', 1.5);
    reads('1 1/2 avocados', 'avocados', 1.5);
    reads('½ l Milch', 'Milch', 500, 'ml');
    reads('1 1/2 l milk', 'milk', 1500, 'ml');
    reads('1/2 cup milk', 'cup milk', 0.5);
    reads('⅓ l Milch', 'Milch', 333.333, 'ml');
    reads('⅛ l Wein', 'Wein', 125, 'ml');
    reads('1/16 l Wein', 'Wein', 62.5, 'ml');
    reads('½ gr. Zwiebel', 'gr. Zwiebel', 0.5);
    reads('1/2 gr. Zwiebel', 'gr. Zwiebel', 0.5);
    reads('½ pound cake', 'pound cake', 0.5);
    reads('半个鸡蛋 1/2 kg', '半个鸡蛋', 500, 'g');
    reads('½个鸡蛋', '个鸡蛋', 0.5);
    reads('１／２個のアボカド', '個のアボカド', 0.5);

    test('every sign has its value', () {
      const signs = {
        '¼': 1 / 4, '½': 1 / 2, '¾': 3 / 4, '⅐': 1 / 7, '⅑': 1 / 9, //
        '⅒': 1 / 10, '⅓': 1 / 3, '⅔': 2 / 3, '⅕': 1 / 5, '⅖': 2 / 5,
        '⅗': 3 / 5, '⅘': 4 / 5, '⅙': 1 / 6, '⅚': 5 / 6, '⅛': 1 / 8, //
        '⅜': 3 / 8, '⅝': 5 / 8, '⅞': 7 / 8,
      };
      signs.forEach((sign, value) {
        expectAmount('$sign pizza', 'pizza', value, null);
        expectAmount('1$sign pizza', 'pizza', 1 + value, null);
      });
    });

    test('below nothing are refused', () {
      for (final line in ['-1/2 l milk', '-½ avocado', 'milk -½ l']) {
        expect(parseMealText(line).errors, [
          const QuantityTooSmallError(1),
        ], reason: line);
      }
    });
  });

  group('multipliers', () {
    reads('2x eggs', 'eggs', 2);
    reads('2 x eggs', 'eggs', 2);
    reads('2X eggs', 'eggs', 2);
    reads('2 × eggs', 'eggs', 2);
    reads('2×eggs', 'eggs', 2);
    reads('2*eggs', 'eggs', 2);
    reads('2 х яйца', 'яйца', 2);
    reads('2х яйца', 'яйца', 2);
    reads('2x鸡蛋', '鸡蛋', 2);
    reads('卵×2', '卵', 2);
    reads('コーヒー×２', 'コーヒー', 2);
    reads('eggs x2', 'eggs', 2);
    reads('eggs x 2', 'eggs', 2);
    reads('eggs 2x', 'eggs', 2);
    reads('eggs×2', 'eggs', 2);
    reads('1/2 x pizza', 'pizza', 0.5);
    reads('2 x 1/2 pizza', 'pizza', 1);
    reads('2 x 4 eggs', 'eggs', 8);
    reads('2x 7up', '7up', 2);
    reads('2 x 3.5% milk', '3.5% milk', 2);
    reads('3 x 330 ml beer', 'beer', 990, 'ml');
    reads('beer 3 x 330 ml', 'beer', 990, 'ml');
    reads('beer 330 ml x 3', 'beer', 990, 'ml');
    reads('3×330毫升啤酒', '啤酒', 990, 'ml');
    // As `3 Cola 330 ml` is read.
    reads('3x Cola 330 ml', 'Cola 330 ml', 3);

    // An x that starts a word multiplies nothing.
    reads('2 x-large eggs', 'x-large eggs', 2);
    reads('2 xylitol gums', 'xylitol gums', 2);
    reads('2 хлеба', 'хлеба', 2);
    reads('Twix 50 g', 'Twix', 50, 'g');
    isName('100xyz toast');
    isName('2xl burger');
    isName('2xBier');
    isName('Twix');

    test('of nothing are refused, whatever they multiply', () {
      for (final line in [
        '0 x eggs',
        '0 x 100 g rice',
        '0 x ${'9' * 400} g a',
      ]) {
        expect(parseMealText(line).errors, [
          const QuantityTooSmallError(1),
        ], reason: line);
      }
    });

    test('are bounded by their product', () {
      expect(parseMealText('6 x 2 kg rice').errors, [
        const QuantityTooLargeError(1, 10000),
      ]);
    });
  });

  group('a number or a slash in a name', () {
    for (final name in [
      '7up',
      'Milk 1/2 fat',
      'Milk 1/2',
      '牛乳1/2',
      'Vitamin B12',
      '3.5% milk',
      '3,5 % Milch',
      '1/2 % milk',
      'Milch 3,5 %',
      '80/20 beef',
      '50/50 juice',
      '1/0 l Milch',
      'Cola 6/330 ml',
      'Omega 3,6,9 capsules',
    ]) {
      isName(name);
    }
    reads('7up 330 ml', '7up', 330, 'ml');
    reads('Milk 1/2 fat 200 ml', 'Milk 1/2 fat', 200, 'ml');
    reads('200 ml 3.5% milk', '3.5% milk', 200, 'ml');
    reads('2 7up', '7up', 2);
    reads('1 80/20 burger', '80/20 burger', 1);
    reads('Vitamin B12 2 g', 'Vitamin B12', 2, 'g');
  });

  group('several foods in one text', () {
    for (final (line, items) in [
      ('1,000 g flour, 2 eggs', [('flour', 1000, 'g'), ('eggs', 2, null)]),
      ('1,5 l Milch, 2 Eier', [('Milch', 1500, 'ml'), ('Eier', 2, null)]),
      ('2 Eier,1.500 g Mehl', [('Eier', 2, null), ('Mehl', 1500, 'g')]),
      ('flour 1,000 g, 2x eggs', [('flour', 1000, 'g'), ('eggs', 2, null)]),
      (
        '½ l Milch, 1/2 Avocado, 2 x Eier; 1 1/2 kg Mehl + 7up',
        [
          ('Milch', 500, 'ml'),
          ('Avocado', 0.5, null),
          ('Eier', 2, null),
          ('Mehl', 1500, 'g'),
          ('7up', null, null),
        ],
      ),
      (
        '3 x 330 ml beer, 1,000 ml water\n1,5 kg rice',
        [('beer', 990, 'ml'), ('water', 1000, 'ml'), ('rice', 1500, 'g')],
      ),
      ('バター1,000g、卵×2', [('バター', 1000, 'g'), ('卵', 2, null)]),
    ]) {
      test(line, () => expect(read(line), items));
    }

    test('one that is refused leaves the others', () {
      final result = parseMealText('1,000 g flour, 0 x eggs, ½ l milk');

      expect(result.items.map((i) => i.quantity), [1000, 500]);
      expect(result.errors, [const QuantityTooSmallError(2)]);
    });
  });

  test('a number or multiplier with no food breaks nothing', () {
    for (final line in ['1/2', '½', '2 x 3', '1,000', '×2', '/', '1/']) {
      expect(parseMealText(line).items, isEmpty, reason: line);
      expect(parseMealText(line).errors, hasLength(1), reason: line);
    }
    expect(read('x'), [('x', null, null)]);
  });

  test('a very long line is read quickly', () {
    final watch = Stopwatch()..start();
    for (final line in [
      '1' * 5000,
      '${'1 x ' * 5000}a',
      'a ${'1 x ' * 5000}',
      'a${'×1' * 5000}',
      'a ${'1/2 ' * 5000}',
      '${'½ ' * 5000}!',
    ]) {
      parseMealText(line);
    }
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  group('a long gap', () {
    final gap = ' ' * 20000;
    for (final (text, food, amount) in [
      ('200 g${gap}rice', 'rice', 200),
      ('rice${gap}200 g', 'rice', 200),
      ('brown${gap}rice 200 g', 'brown rice', 200),
      ('1$gap% milk', '1 % milk', null),
      ('rice${gap}1x9z', 'rice 1x9z', null),
    ]) {
      test('is read at once: "$food", $amount', () {
        final watch = Stopwatch()..start();
        final item = parseMealText(text).items.single;
        expect(item.query, food);
        expect(item.quantity, amount);
        // Seconds to minutes when each space is rescanned.
        expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      });
    }
  });
}
