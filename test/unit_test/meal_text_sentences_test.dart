import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/voice/dictation_transcript.dart';
import 'package:opennutritracker/features/add_meal/util/meal_search_match.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

/// Text punctuated as sentences, as iOS dictation writes it, read by the
/// parser without a model.
void main() {
  List<(String, double?, String?)> read(String text) {
    final result = parseMealText(text);
    expect(result.errors, isEmpty, reason: text);
    return [for (final i in result.items) (i.query, i.quantity, i.unit)];
  }

  void reads(String text, List<(String, double?, String?)> items) =>
      test('"$text"', () => expect(read(text), items));

  group('the punctuation that ends a sentence is no part of the food', () {
    reads('Black coffee.', [('Black coffee', null, null)]);
    reads('Black coffee!', [('Black coffee', null, null)]);
    reads('Black coffee?', [('Black coffee', null, null)]);
    reads('Black coffee...', [('Black coffee', null, null)]);
    reads('Black coffee . ', [('Black coffee', null, null)]);
    reads('2 eggs.', [('eggs', 2, null)]);
    reads('Rice 200 g.', [('Rice', 200, 'g')]);
    reads('Rice 200 g!', [('Rice', 200, 'g')]);
    reads('Rice 200.', [('Rice', 200, null)]);
    reads('Two eggs, toast and black coffee.', [
      ('Two eggs', null, null),
      ('toast and black coffee', null, null),
    ]);
    reads('¿2 huevos?', [('huevos', 2, null)]);
    reads('¡Un café!', [('Un café', null, null)]);
    reads('两个鸡蛋。', [('两个鸡蛋', null, null)]);
  });

  test("a dictated name finds the user's own food", () {
    final own = MealEntity(
      code: 'own',
      name: 'Black coffee',
      url: null,
      mealQuantity: null,
      mealUnit: null,
      servingQuantity: null,
      servingUnit: null,
      servingSize: null,
      nutriments: MealNutrimentsEntity.empty(),
      source: MealSourceEntity.custom,
    );
    final query = parseMealText('Black coffee.').items.single.query;
    expect(mealHasPhrase(own, query), isTrue);
  });

  group('sentences are separate foods', () {
    reads('200 g rice. 150 g chicken.', [
      ('rice', 200, 'g'),
      ('chicken', 150, 'g'),
    ]);
    // A partial result, or a recognizer that leaves the last stop out.
    reads('200 g rice. 150 g chicken', [
      ('rice', 200, 'g'),
      ('chicken', 150, 'g'),
    ]);
    reads('Rice 200 g. Chicken 150 g.', [
      ('Rice', 200, 'g'),
      ('Chicken', 150, 'g'),
    ]);
    reads('Two eggs. Toast with butter. Black coffee.', [
      ('Two eggs', null, null),
      ('Toast with butter', null, null),
      ('Black coffee', null, null),
    ]);
    reads('1 toast! 2 eggs? 3 apples.', [
      ('toast', 1, null),
      ('eggs', 2, null),
      ('apples', 3, null),
    ]);
    reads('2 eggs, toast. 1.5 l water.', [
      ('eggs', 2, null),
      ('toast', null, null),
      ('water', 1500, 'ml'),
    ]);
    reads("2 M&M's. 3 eggs.", [("M&M's", 2, null), ('eggs', 3, null)]);
    test('before a fraction', () {
      expect(parseMealText('200 g rice. ½ avocado.').items, hasLength(2));
    });
  });

  group('in the languages the app ships', () {
    reads('200 g Reis. 150 g Hähnchen.', [
      ('Reis', 200, 'g'),
      ('Hähnchen', 150, 'g'),
    ]);
    reads('Ein Ei. 200 g Reis.', [('Ein Ei', null, null), ('Reis', 200, 'g')]);
    reads('1 bardak su. 2 yumurta.', [
      ('bardak su', 1, null),
      ('yumurta', 2, null),
    ]);
    reads('2 huevos. 200 ml leche.', [
      ('huevos', 2, null),
      ('leche', 200, 'ml'),
    ]);
    reads('Tostada. ¿2 huevos?', [
      ('Tostada', null, null),
      ('huevos', 2, null),
    ]);
    reads('100 g di pasta. 1 mela.', [
      ('di pasta', 100, 'g'),
      ('mela', 1, null),
    ]);
    reads('200 g ryżu. 2 jajka.', [('ryżu', 200, 'g'), ('jajka', 2, null)]);
    reads('200 g rýže. 2 vejce.', [('rýže', 200, 'g'), ('vejce', 2, null)]);
    reads('200 g ryže. 2 vajcia.', [('ryže', 200, 'g'), ('vajcia', 2, null)]);
    reads('200 g rizs. 2 tojás.', [('rizs', 200, 'g'), ('tojás', 2, null)]);
    reads('200 g pilav. 2 yumurta.', [
      ('pilav', 200, 'g'),
      ('yumurta', 2, null),
    ]);
    reads('200 г риса. 2 яйца.', [('риса', 200, 'g'), ('яйца', 2, null)]);
    reads('200 г рису. 2 яйця.', [('рису', 200, 'g'), ('яйця', 2, null)]);
    reads('200克米饭。150克鸡肉。', [('米饭', 200, 'g'), ('鸡肉', 150, 'g')]);
  });

  group('a full stop that ends no sentence separates nothing', () {
    reads('1.5 l milk', [('milk', 1500, 'ml')]);
    reads('0.5 l water.', [('water', 500, 'ml')]);
    reads('Water 0.5 l.', [('Water', 500, 'ml')]);
    reads('1.500 kg Mehl', [('Mehl', 1500, 'g')]);
    reads('12 fl.oz cola', [('cola', 12, 'fl.oz')]);
    reads('12 fl. oz. cola.', [('cola', 12, 'fl.oz')]);
    reads('Cola 12 fl. oz.', [('Cola', 12, 'fl.oz')]);
    reads('Steak 7.5 oz.', [('Steak', 7.5, 'oz')]);
    reads('7.5 oz. steak.', [('steak', 7.5, 'oz')]);
    reads('100 g. Toast.', [('Toast', 100, 'g')]);
    reads('2 tbsp. sugar', [('tbsp. sugar', 2, null)]);
    reads('2 Tbsp. Sugar.', [('Tbsp. Sugar', 2, null)]);
    reads('2 EL. Zucker.', [('EL. Zucker', 2, null)]);
    reads('2 ст. л. сахара.', [('ст. л. сахара', 2, null)]);
    reads('1 Pck. Vanillezucker.', [('Pck. Vanillezucker', 1, null)]);
    reads('ca. 200 g Reis.', [('ca. 200 g Reis', null, null)]);
    reads('Reis ca. 200 g.', [('Reis ca.', 200, 'g')]);
    reads('Approx. 200 g rice.', [('Approx. 200 g rice', null, null)]);
    reads('Kb. 200 g rizs.', [('Kb. 200 g rizs', null, null)]);
    reads('St. Galler Bratwurst.', [('St. Galler Bratwurst', null, null)]);
    reads('1 St. Galler Bratwurst.', [('St. Galler Bratwurst', 1, null)]);
    reads('Dr. Oetker Pizza.', [('Dr. Oetker Pizza', null, null)]);
    reads("Gen. Tso's Chicken.", [("Gen. Tso's Chicken", null, null)]);
    reads('Mrs. Fields Cookies.', [('Mrs. Fields Cookies', null, null)]);
    reads('S.Pellegrino 0.5 l.', [('S.Pellegrino', 500, 'ml')]);
    reads('Joghurt z.B. Natur.', [('Joghurt z.B. Natur', null, null)]);
    reads('Bourbon J.D.', [('Bourbon J.D.', null, null)]);
    reads('getr. Tomaten.', [('getr. Tomaten', null, null)]);
    // Typed, and not punctuated as sentences.
    reads('ital. Salami', [('ital. Salami', null, null)]);
    reads('Toast. with butter.', [('Toast. with butter', null, null)]);
    reads('Nr. 5 Nudeln.', [('Nr. 5 Nudeln', null, null)]);
    reads('1. 2 eggs', [('1. 2 eggs', null, null)]);

    test('1.500 g', () {
      expect(parseMealText('1.500 g Mehl.').items.single.query, 'Mehl');
    });
  });

  test('an amount after a full stop belongs to the food before it', () {
    expect(read('Rice. 200 g.'), [('Rice', 200, 'g')]);
    expect(read('Rice. 200 g. Chicken. 150 g.'), [
      ('Rice', 200, 'g'),
      ('Chicken', 150, 'g'),
    ]);
  });

  test('a refused sentence is numbered and leaves the others', () {
    final result = parseMealText('200 g rice. 0 g salt. 2 eggs.');
    expect(result.items.map((i) => i.query), ['rice', 'eggs']);
    expect(result.errors, [const QuantityTooSmallError(2)]);
  });

  test('punctuation alone is refused, and nothing is nothing', () {
    for (final text in ['.', '...', '?!', '。', '. . .']) {
      expect(parseMealText(text).items, isEmpty, reason: text);
    }
    expect(parseMealText('').hasErrors, isFalse);
    expect(parseMealText(' \n ').hasErrors, isFalse);
  });

  test('a very long text is read quickly', () {
    final watch = Stopwatch()..start();
    for (final text in [
      '.' * 20000,
      '${'.' * 20000}a',
      'a. ' * 10000,
      'rice. ' * 10000,
      '2 eggs. ' * 5000,
      '${'a' * 20000}.',
    ]) {
      parseMealText(text);
    }
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('a model is still asked about the line as it was segmented', () {
    // textStatesAUnit judges a model's reply; sentences are not its business.
    expect(textStatesAUnit('200 g rice. 2 eggs.'), isTrue);
    expect(textStatesAUnit('Ein Glas Milch. 2 Eier.'), isFalse);
  });

  group('dictated', () {
    test('sentences in two recognizer segments', () {
      final t = DictationTranscript()
        ..update('200 g rice.', isFinal: true)
        ..update('150 g chicken.', isFinal: true);
      expect(read(t.text), [('rice', 200, 'g'), ('chicken', 150, 'g')]);
    });

    test('a pause without a full stop does not separate', () {
      final t = DictationTranscript()
        ..update('200 g rice', isFinal: true)
        ..update('and beans', isFinal: true);
      expect(read(t.text), [('rice and beans', 200, 'g')]);
    });

    test('a correction while speaking replaces the stop heard before', () {
      final t = DictationTranscript()
        ..update('200 g rice.', isFinal: false)
        ..update('200 g rice pudding', isFinal: false);
      expect(read(t.text), [('rice pudding', 200, 'g')]);
      t.update('200 g rice pudding. 2 eggs.', isFinal: true);
      expect(read(t.text), [('rice pudding', 200, 'g'), ('eggs', 2, null)]);
    });
  });
}
