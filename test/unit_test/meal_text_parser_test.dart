import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

void main() {
  group('parseMealText segmentation', () {
    test('a single item with no separator at all is one segment', () {
      final result = parseMealText('black coffee');

      expect(result.errors, isEmpty);
      expect(result.items, hasLength(1));
      expect(result.items.single.query, 'black coffee');
    });

    test('splits on comma when the comma is not a decimal point', () {
      final result = parseMealText('toast, eggs');

      expect(result.items.map((i) => i.query), ['toast', 'eggs']);
    });

    test('splits on semicolon, newline, and plus', () {
      final result = parseMealText('toast; eggs\nbacon+coffee');

      expect(result.items.map((i) => i.query), [
        'toast',
        'eggs',
        'bacon',
        'coffee',
      ]);
    });

    test('all four separators together in one input', () {
      final result = parseMealText('toast, eggs; bacon\ncoffee+juice');

      expect(result.items.map((i) => i.query), [
        'toast',
        'eggs',
        'bacon',
        'coffee',
        'juice',
      ]);
    });

    test(
      'a comma with digits on both sides is a decimal point, not a separator',
      () {
        final result = parseMealText('1,5 l milk');

        expect(result.items, hasLength(1));
      },
    );

    test('a comma with no digit before it is a separator', () {
      final result = parseMealText('toast,2 eggs');

      // Two segments: 'toast' and '2 eggs'. Quantity/unit extraction turns
      // the second into query 'eggs' + quantity 2 — see the extraction
      // group below for that behavior in isolation.
      expect(result.items, hasLength(2));
      expect(result.items.map((i) => i.query), ['toast', 'eggs']);
    });

    test(
      'a comma followed by a space is a separator even between digits and letters',
      () {
        final result = parseMealText('100g toast, 2 eggs');

        expect(result.items, hasLength(2));
        expect(result.items.map((i) => i.query), ['toast', 'eggs']);
      },
    );

    test('empty segments are skipped, not errors', () {
      final result = parseMealText('toast,, eggs,');

      expect(result.errors, isEmpty);
      expect(result.items.map((i) => i.query), ['toast', 'eggs']);
    });

    test('empty string input produces no items and no errors', () {
      final result = parseMealText('');

      expect(result.items, isEmpty);
      expect(result.errors, isEmpty);
    });

    test('whitespace-only input produces no items and no errors', () {
      final result = parseMealText('   ');

      expect(result.items, isEmpty);
      expect(result.errors, isEmpty);
    });
  });

  group('parseMealText CJK separators', () {
    // A Chinese, Japanese or Korean keyboard emits these by default, so
    // without them a user typing a list the only way their keyboard offers
    // gets one unparsed row regardless of what the placeholder shows.
    test('the ideographic comma separates items', () {
      final result = parseMealText('100g 吐司、250ml 牛奶、黑咖啡');

      expect(result.errors, isEmpty);
      expect(result.items.map((i) => i.query), ['吐司', '牛奶', '黑咖啡']);
      expect(result.items.map((i) => i.quantity), [100, 250, null]);
    });

    test('the fullwidth comma and semicolon separate items', () {
      expect(parseMealText('100g 吐司，250ml 牛奶').items, hasLength(2));
      expect(parseMealText('100g 吐司；250ml 牛奶').items, hasLength(2));
    });

    test('the ideographic space is treated as whitespace', () {
      // U+3000 is matched by \\s, so a quantity separated from the food by
      // one is still recognised.
      final item = parseMealText('100g\u3000吐司').items.single;

      expect(item.query, '吐司');
      expect(item.quantity, 100);
      expect(item.unit, 'g');
    });

    test('CJK and ASCII separators mix in one line', () {
      final result = parseMealText('100g toast，2 eggs、200ml milk');

      expect(result.items.map((i) => i.query), ['toast', 'eggs', 'milk']);
    });

    test('none of them carries a decimal meaning', () {
      // Unlike ',' these never need the digit-on-both-sides guard, so a
      // number on both sides must still split. The leading '1' then has no
      // letters and is reported rather than logged, which is the proof the
      // split happened at all.
      final result = parseMealText('1，5 l milk');

      expect(result.items.single.quantity, 5000);
      expect(result.items.single.unit, 'ml');
      expect(result.errors, [InvalidFoodNameError(1)]);
    });
  });

  group('parseMealText quantity/unit extraction', () {
    test('leading quantity with no space before the unit (100g toast)', () {
      final item = parseMealText('100g toast').items.single;

      expect(item.query, 'toast');
      expect(item.quantity, 100);
      expect(item.unit, 'g');
    });

    test('trailing quantity with no space before the unit (toast 100g)', () {
      final item = parseMealText('toast 100g').items.single;

      expect(item.query, 'toast');
      expect(item.quantity, 100);
      expect(item.unit, 'g');
    });

    test(
      'a space between the number and the unit is also accepted (1.5 l milk)',
      () {
        // Unit normalization (l -> ml x1000) is covered in detail in the
        // group below; this just confirms the space-before-unit case is
        // recognized as quantity+unit at all.
        final item = parseMealText('1.5 l milk').items.single;

        expect(item.query, 'milk');
        expect(item.quantity, isNotNull);
        expect(item.unit, isNotNull);
      },
    );

    test('quantity with no unit (2 eggs)', () {
      final item = parseMealText('2 eggs').items.single;

      expect(item.query, 'eggs');
      expect(item.quantity, 2);
      expect(item.unit, isNull);
    });

    test('no quantity at all (black coffee) leaves both fields null', () {
      final item = parseMealText('black coffee').items.single;

      expect(item.query, 'black coffee');
      expect(item.quantity, isNull);
      expect(item.unit, isNull);
    });

    test('unit matching is case-insensitive and normalized to lowercase', () {
      final item = parseMealText('100G toast').items.single;

      expect(item.unit, 'g');
    });

    test('an unrecognized unit-like token is left as part of the query', () {
      final item = parseMealText('100xyz toast').items.single;

      expect(item.query, '100xyz toast');
      expect(item.quantity, isNull);
      expect(item.unit, isNull);
    });

    test('a negative quantity is rejected, not swallowed into the query', () {
      // The number pattern matches the leading '-' on purpose. If it did
      // not, the segment would fall through to the food search as the
      // literal query '-5g sugar' and the review row would quietly apply
      // the default amount — the user typed -5 and would get 100. Matching
      // it routes the input into the same bound that rejects '0g water'.
      final result = parseMealText('-5g sugar');

      expect(result.items, isEmpty);
      expect(result.errors, [QuantityTooSmallError(1)]);
    });

    test('a negative trailing quantity is rejected too', () {
      final result = parseMealText('sugar -5g');

      expect(result.items, isEmpty);
      expect(result.errors, [QuantityTooSmallError(1)]);
    });

    test('a negative kg quantity is rejected after conversion', () {
      final result = parseMealText('-5kg flour');

      expect(result.items, isEmpty);
      expect(result.errors, [QuantityTooSmallError(1)]);
    });

    test('a lone negative number is still an invalid food name', () {
      // No whitespace, so neither quantity regex matches and the segment
      // reaches FoodNameValidator whole — which rejects it for having no
      // letters, not for its sign.
      final result = parseMealText('-123');

      expect(result.items, isEmpty);
      expect(result.errors, [InvalidFoodNameError(1)]);
    });

    test('a hyphen inside a food name is left alone', () {
      // The '-' only reads as a sign when it is glued to the digits of a
      // quantity; hyphenated names must not be disturbed.
      final result = parseMealText('low-fat milk, 100g Coca-Cola');

      expect(result.errors, isEmpty);
      expect(result.items.map((i) => i.query), ['low-fat milk', 'Coca-Cola']);
    });
  });

  group('parseMealText multi-word foods with a bare quantity', () {
    // Regression: the unit group used to be a bare ([a-zA-Z]*), which
    // greedily took the first word of the food name as a candidate unit
    // and then discarded the whole match when it turned out not to be
    // one. '2 eggs' survived only because a single trailing word forced
    // the engine to backtrack into the no-unit reading; anything longer
    // silently lost its quantity.
    test('a two-word food keeps its quantity', () {
      final item = parseMealText('2 chicken breasts').items.single;

      expect(item.query, 'chicken breasts');
      expect(item.quantity, 2);
      expect(item.unit, isNull);
    });

    test('a three-word food keeps its quantity', () {
      final item = parseMealText('4 chocolate chip cookies').items.single;

      expect(item.query, 'chocolate chip cookies');
      expect(item.quantity, 4);
      expect(item.unit, isNull);
    });

    test('a food whose first word starts with a unit letter', () {
      // 'lemons' begins with 'l'; the unit group must not claim it.
      final item = parseMealText('2 lemons').items.single;

      expect(item.query, 'lemons');
      expect(item.quantity, 2);
      expect(item.unit, isNull);
    });

    test('an explicit unit before a multi-word food still parses', () {
      final item = parseMealText('200g chicken breasts').items.single;

      expect(item.query, 'chicken breasts');
      expect(item.quantity, 200);
      expect(item.unit, 'g');
    });

    test('several multi-word items in one line', () {
      final result = parseMealText('2 boiled eggs, 3 slices bread');

      expect(result.errors, isEmpty);
      expect(result.items.map((i) => i.query), ['boiled eggs', 'slices bread']);
      expect(result.items.map((i) => i.quantity), [2, 3]);
    });
  });

  group('parseMealText leaves the food name as the user typed it', () {
    // Regression: decimal commas used to be rewritten to '.' across the
    // whole input before segmentation, which also rewrote commas inside
    // food names — so the string handed to the food search contained
    // characters the user never typed.
    test('a comma inside a food name is not rewritten', () {
      final item = parseMealText('yoghurt 3,5% fat').items.single;

      expect(item.query, 'yoghurt 3,5% fat');
    });

    test('repeated digit-commas inside a food name are not rewritten', () {
      final item = parseMealText('Omega 3,6,9 capsules').items.single;

      expect(item.query, 'Omega 3,6,9 capsules');
    });

    test('a decimal comma in the quantity is still parsed as a number', () {
      // The conversion happens only on the number actually matched, so
      // this keeps working while the two cases above are left alone.
      final item = parseMealText('0,5kg rice').items.single;

      expect(item.query, 'rice');
      expect(item.quantity, 500);
      expect(item.unit, 'g');
    });
  });

  group('parseMealText unit normalization', () {
    test('kg is converted to g, quantity times 1000', () {
      final item = parseMealText('1kg flour').items.single;

      expect(item.quantity, 1000);
      expect(item.unit, 'g');
    });

    test('l is converted to ml, quantity times 1000 (period decimal)', () {
      final item = parseMealText('1.5 l milk').items.single;

      expect(item.quantity, 1500);
      expect(item.unit, 'ml');
    });

    test('l is converted to ml, quantity times 1000 (comma decimal)', () {
      // '1,5' is normalized to the decimal 1.5 before segmentation (the
      // digit-digit comma rule), so this is one item, not two.
      final result = parseMealText('1,5 l milk');
      final item = result.items.single;

      expect(item.query, 'milk');
      expect(item.quantity, 1500);
      expect(item.unit, 'ml');
    });

    test('g, ml, and oz pass through unchanged', () {
      final results = [
        parseMealText('100g toast').items.single,
        parseMealText('100ml juice').items.single,
        parseMealText('4oz steak').items.single,
      ];

      expect(results.map((i) => i.unit), ['g', 'ml', 'oz']);
      expect(results.map((i) => i.quantity), [100, 100, 4]);
    });
  });

  group('parseMealText food-name validation', () {
    test('a segment with no letters (123) is rejected', () {
      final result = parseMealText('123');

      expect(result.items, isEmpty);
      expect(result.errors, [InvalidFoodNameError(1)]);
    });

    test('a valid segment after a rejected one keeps its own item number', () {
      final result = parseMealText('123, toast');

      expect(result.errors, [InvalidFoodNameError(1)]);
      expect(result.items.single.query, 'toast');
    });

    test('empty segments do not consume an item number', () {
      // The leading empty segment (before the comma) is skipped silently,
      // so the invalid '123' is still 'Item 1', not 'Item 2'.
      final result = parseMealText(',123');

      expect(result.errors, [InvalidFoodNameError(1)]);
    });
  });

  group('parseMealText quantity bounds', () {
    test('a quantity of 0 is rejected', () {
      final result = parseMealText('0g water');

      expect(result.items, isEmpty);
      expect(result.errors, [QuantityTooSmallError(1)]);
    });

    test('a quantity over 10000 is rejected', () {
      final result = parseMealText('10001g flour');

      expect(result.items, isEmpty);
      expect(result.errors, [QuantityTooLargeError(1, 10000)]);
    });

    test('exactly 10000 is accepted', () {
      final result = parseMealText('10000g flour');

      expect(result.errors, isEmpty);
      expect(result.items.single.quantity, 10000);
    });

    test('the 10000 bound applies after kg -> g conversion, not before', () {
      // 15 kg converts to 15000 g, which exceeds the bound — it must not
      // be evaluated as 15 (under the bound) before the x1000 conversion.
      final result = parseMealText('15kg flour');

      expect(result.items, isEmpty);
      expect(result.errors, [QuantityTooLargeError(1, 10000)]);
    });
  });

  group('parseMealText unit invariant', () {
    // The app's UnitDropdownItem.toString() values (meal_detail_bloc.dart).
    // A future unit addition there without a matching update here should
    // fail this test rather than silently reach the app's g/ml fallback.
    const validUnitDropdownValues = {
      'g',
      'ml',
      'g/ml',
      'oz',
      'fl.oz',
      'serving',
    };

    test(
      'every parsed unit is null or one of the six UnitDropdownItem values',
      () {
        const inputs = [
          '100g toast',
          'toast 100g',
          '1,5 l milk',
          '1kg flour',
          '4oz steak',
          '2 eggs',
          'black coffee',
          '100G toast',
          '100xyz toast',
          '100g toast, 2 eggs; bacon+coffee\nwater',
        ];

        for (final input in inputs) {
          for (final item in parseMealText(input).items) {
            if (item.unit != null) {
              expect(
                validUnitDropdownValues.contains(item.unit),
                isTrue,
                reason: 'unexpected unit "${item.unit}" from input "$input"',
              );
            }
          }
        }
      },
    );
  });

  group('a unit nobody wrote (#977)', () {
    // Every payload below was captured from the device, through the shipping
    // client, with a real key. They are what the two providers actually
    // answered — not what the schema asks for.

    test('anthropic answering a litre for a glass is dropped', () {
      // `ein Glas Milch` → `1 l`, normalised x1000 to 1000 ml, logged as
      // 470 kcal for a glass of milk. The whole reason this rule exists.
      final result = validateParsedMealItems(
        const [ParsedMealItem(query: 'Milch', quantity: 1, unit: 'l')],
        statedIn: 'ein Glas Milch',
      );

      expect(result.items.single.unit, isNull);
      expect(
        result.items.single.quantity,
        1,
        reason: 'dropped before the x1000, or the number cannot be put back',
      );
    });

    test('the same phrase answered as a millilitre is dropped too', () {
      // The other half of the coin flip: same input, same provider, `1 ml`.
      final result = validateParsedMealItems(
        const [ParsedMealItem(query: 'Milch', quantity: 1, unit: 'ml')],
        statedIn: 'ein Glas Milch',
      );

      expect(result.items.single.unit, isNull);
    });

    test('`l` inside `Glas` is not a stated unit', () {
      // A substring test reports a unit here, which would keep the litre and
      // change nothing. The token test is the fix.
      expect(textStatesAUnit('ein Glas Milch'), isFalse);
    });

    test('a stated unit is corroborated and kept', () {
      final result = validateParsedMealItems(
        const [ParsedMealItem(query: 'Milch', quantity: 200, unit: 'ml')],
        statedIn: '200ml Milch',
      );

      expect(result.items.single.unit, 'ml');
      expect(result.items.single.quantity, 200);
    });

    test('a stated litre still converts', () {
      // The conversion this rule must not break: it exists because dropping
      // a real litre silently logged 1.5 g/ml.
      final result = validateParsedMealItems(
        const [ParsedMealItem(query: 'Milch', quantity: 1.5, unit: 'l')],
        statedIn: '1,5 l Milch',
      );

      expect(result.items.single.unit, 'ml');
      expect(result.items.single.quantity, 1500);
    });

    test('a mixed line keeps its weight and its count', () {
      // The check must not reach the ordinary case.
      final result = validateParsedMealItems(
        const [
          ParsedMealItem(query: 'Toast', quantity: 100, unit: 'g'),
          ParsedMealItem(query: 'Eier', quantity: 2),
        ],
        statedIn: '100g Toast, 2 Eier',
      );

      expect(result.items.first.unit, 'g');
      expect(result.items.first.quantity, 100);
      expect(result.items.last.quantity, 2);
      expect(result.items.last.unitUnconfirmed, isFalse);
    });

    test('the portion key survives, since it is not a unit', () {
      // Both providers answer `drei Scheiben Brot` correctly via `portion`,
      // and that is the field the dropped unit should have been.
      final result = validateParsedMealItems(
        const [
          ParsedMealItem(query: 'Brot', quantity: 3, portion: 'Scheiben'),
        ],
        statedIn: 'zwei Eier und drei Scheiben Brot',
      );

      expect(result.items.single.portion, 'Scheiben');
      expect(result.items.single.quantity, 3);
    });

    test('without the text nothing is dropped', () {
      // The photo path passes no text and has its own counts-only filter;
      // omitting the argument must behave exactly as before.
      final result = validateParsedMealItems(const [
        ParsedMealItem(query: 'Milch', quantity: 1, unit: 'l'),
      ]);

      expect(result.items.single.unit, 'ml');
      expect(result.items.single.quantity, 1000);
    });
  });

  group('an amount inside a phrase states a unit', () {
    for (final text in [
      'a 330 ml can of coke and a cheeseburger',
      '1 apple and 30 g almonds',
      'grey peas with bacon, 300 g',
      'a 1.5l bottle of water',
      'a 0.5 L beer',
      '一碗200克米饭',
      // Joined to the word it describes, as English and German write it.
      'a 12-oz steak with salad',
      'eine 330-ml-Dose Cola',
      'eine 0,5-l-Flasche Wasser',
      // A Latin symbol in a script that puts no space after it.
      '一碗200g米饭',
      '牛乳200mlとパン',
      '우유 200ml랑 빵',
      // `fl.oz` is a unit the model may answer with.
      'a 12 fl oz can of coke',
      'a 12 fl. oz. can of coke',
      // Amounts under one.
      'a ½ l bottle of water',
      'a 1½ l bottle of water',
      'a .5 l bottle of water',
      '3x330ml beer',
    ]) {
      test(text, () => expect(textStatesAUnit(text), isTrue));
    }

    for (final text in [
      '2 large eggs',
      '3 lemons and a glass of milk',
      'vitamin B12 tablet',
      'a bowl of borscht with sour cream',
      '4 olives and 2 lychees',
      '1 egg and 5 gummies',
      '3x large eggs',
    ]) {
      test('but not $text', () => expect(textStatesAUnit(text), isFalse));
    }

    test('so the model\'s unit is kept', () {
      // The model answered 330 ml; with the unit dropped, the bare 330 was
      // logged as 330 servings of coke.
      final result = validateParsedMealItems(
        const [ParsedMealItem(query: 'coke', quantity: 330, unit: 'ml')],
        statedIn: 'a 330 ml can of coke and a cheeseburger',
      );

      expect(result.items.single.unit, 'ml');
      expect(result.items.single.quantity, 330);
    });

    // #1759: both models tried there answered `3 ml` to this line.
    for (final text in ['3 x 330 ml beer', '3x330ml beer', '3 × 330 ml beer']) {
      test('but not for the count in $text', () {
        ParsedMealItem read(double quantity) => validateParsedMealItems([
          ParsedMealItem(query: 'beer', quantity: quantity, unit: 'ml'),
        ], statedIn: text).items.single;

        expect(read(3).unit, isNull);
        expect(read(3).quantity, 3);
        // One can of the three.
        expect(read(330).unit, isNull);
        expect(read(330).unitUnconfirmed, isTrue);
        expect(read(990).unit, 'ml');
      });
    }

    test('unless the same number is an amount as well', () {
      final result = validateParsedMealItems(const [
        ParsedMealItem(query: 'pasta', quantity: 200, unit: 'g'),
        ParsedMealItem(query: 'salt', quantity: 2, unit: 'g'),
      ], statedIn: '2 x 100 g pasta and 2 g salt');

      expect(result.items.map((item) => item.unit), ['g', 'g']);
    });

    // With packs of one, the total is the same number as the count.
    for (final (text, unit, quantity, base) in [
      ('100 g nuts, 2 x 1 kg potatoes', 'kg', 2000, 'g'),
      ('2 x 1 kg potatoes', 'kg', 2000, 'g'),
      ('2x1kg potatoes', 'KG', 2000, 'g'),
      ('2 x 1.0 l water', 'l', 2000, 'ml'),
      ('2 x 1千克 土豆', 'kg', 2000, 'g'),
      ('2 x 330 ml cola, 2 x 1 l water', 'l', 2000, 'ml'),
      ('2 x 330 ml cola, 4 x 0,5 l water', 'l', 2000, 'ml'),
    ]) {
      test('and the total of $text keeps its unit', () {
        final item = validateParsedMealItems([
          ParsedMealItem(query: 'x', quantity: 2, unit: unit),
        ], statedIn: text).items.single;

        expect(item.quantity, quantity);
        expect(item.unit, base);
      });
    }

    for (final (text, unit) in [
      ('2 x 330 ml cola, 2 x 1 l water', 'ml'),
      ('2 x 330 ml beer, 2 x 1 kg potatoes', 'ml'),
      ('100 g nuts, 2 x 330 ml beer', 'l'),
      ('100 g nuts, 2 x 330 ml beer', 'oz'),
      ('100 g nuts, 2 x 1½ l water', 'l'),
      ('100 g nuts, 2 x .1 l water', 'l'),
      ('100 g nuts, 2 x 10 kg potatoes', 'kg'),
    ]) {
      test('while 2 $unit is still a count in $text', () {
        final item = validateParsedMealItems([
          ParsedMealItem(query: 'x', quantity: 2, unit: unit),
        ], statedIn: text).items.single;

        expect(item.quantity, 2);
        expect(item.unit, isNull);
      });
    }

    // The text and the reply spell a fluid ounce differently. A plain `oz` in
    // the reply is a weight, which the text does not state.
    for (final (unit, kept) in [('fl.oz', 'fl.oz'), ('oz', null)]) {
      test('and a fluid ounce stated beside a count, answered in $unit', () {
        final item = validateParsedMealItems([
          ParsedMealItem(query: 'rum', quantity: 2, unit: unit),
        ], statedIn: '2 x 330 ml cola and 2 fl oz rum').items.single;

        expect(item.unit, kept);
        expect(item.unitUnconfirmed, kept == null);
      });
    }

    test('and a count of volumes says nothing about a weight', () {
      final item = validateParsedMealItems(const [
        ParsedMealItem(query: 'mince', quantity: 2, unit: 'lb'),
      ], statedIn: '2 x 330 ml beer, 2 pounds of mince').items.single;

      expect(item.quantity, closeTo(907.18, 0.01));
      expect(item.unit, 'g');
    });
  });

  group('validateParsedMealItems', () {
    // The gate every non-deterministic source passes through, so a model
    // can never reach the diary under looser rules than the regex does.
    test('keeps a well-formed item unchanged', () {
      final result = validateParsedMealItems(const [
        ParsedMealItem(query: 'toast', quantity: 100, unit: 'g'),
      ]);

      expect(result.items.single.query, 'toast');
      expect(result.items.single.quantity, 100);
      expect(result.items.single.unit, 'g');
      expect(result.errors, isEmpty);
    });

    test('applies the same bounds parseMealText applies', () {
      final result = validateParsedMealItems(const [
        ParsedMealItem(query: '123'),
        ParsedMealItem(query: 'water', quantity: 0, unit: 'ml'),
        ParsedMealItem(query: 'flour', quantity: 15000, unit: 'g'),
      ]);

      expect(result.items, isEmpty);
      expect(result.errors, const [
        InvalidFoodNameError(1),
        QuantityTooSmallError(2),
        QuantityTooLargeError(3, 10000),
      ]);
    });

    test('numbers errors by position so the user can find the item', () {
      final result = validateParsedMealItems(const [
        ParsedMealItem(query: 'toast', quantity: 100, unit: 'g'),
        ParsedMealItem(query: '456'),
      ]);

      expect(result.items.single.query, 'toast');
      expect(result.errors, const [InvalidFoodNameError(2)]);
    });

    test('drops an unconvertible unit but keeps the food and the amount', () {
      // Refusing the row outright would lose a usable food over a unit the
      // review row can default better than we can guess.
      final result = validateParsedMealItems(const [
        ParsedMealItem(query: 'flour', quantity: 2, unit: 'cups'),
      ]);

      expect(result.items.single.unit, isNull);
      expect(result.items.single.quantity, 2);
      expect(result.errors, isEmpty);
    });

    test('normalizes kg and l the way parseMealText does', () {
      // Previously dropped, on the reasoning that nothing had normalized
      // them. A model reports litres, and dropping the unit silently was
      // worse than converting it — the model answered `1.5 l` as `1.5 ml`
      // when the enum offered no litre, a thousandfold under-count.
      final kg = validateParsedMealItems(const [
        ParsedMealItem(query: 'flour', quantity: 2, unit: 'kg'),
      ]).items.single;
      expect(kg.quantity, 2000);
      expect(kg.unit, 'g');

      final litres = validateParsedMealItems(const [
        ParsedMealItem(query: 'milk', quantity: 1.5, unit: 'l'),
      ]).items.single;
      expect(litres.quantity, 1500);
      expect(litres.unit, 'ml');
    });

    test('bounds are applied after normalizing, not before', () {
      // 15 kg is 15000 g, over the maximum. Checking first would let it
      // through as a harmless-looking 15.
      final result = validateParsedMealItems(const [
        ParsedMealItem(query: 'flour', quantity: 15, unit: 'kg'),
      ]);

      expect(result.items, isEmpty);
      expect(result.errors, [const QuantityTooLargeError(1, 10000)]);
    });

    test('is not fooled by the casing a caller sends', () {
      // parseMealText lower-cases what it extracts; this entry point takes
      // whatever a caller supplies. A model answering `KG` would otherwise
      // lose its unit and keep its number as a bare count — 2 instead of
      // 2000 g, through casing alone.
      for (final written in ['KG', 'Kg', 'kg']) {
        final result = validateParsedMealItems([
          ParsedMealItem(query: 'flour', quantity: 2, unit: written),
        ]);
        expect(result.items.single.quantity, 2000, reason: written);
        expect(result.items.single.unit, 'g', reason: written);
      }
      expect(
        validateParsedMealItems(const [
          ParsedMealItem(query: 'milk', quantity: 1, unit: 'L'),
        ]).items.single.quantity,
        1000,
      );
    });

    test('a unit the app cannot convert is dropped, the number kept', () {
      // `2 tbsp` becoming `2 g` is a thirteenfold under-count nobody is
      // shown. A bare `2` is a number the review row already questions.
      final result = validateParsedMealItems(const [
        ParsedMealItem(query: 'olive oil', quantity: 2, unit: 'tbsp'),
      ]);

      expect(result.items.single.quantity, 2);
      expect(result.items.single.unit, isNull);
    });

    test('a unit with no quantity is dropped, not presented as stated', () {
      // parseMealText cannot produce this pair, so downstream code was
      // written assuming it never happens. A model can produce it.
      final result = validateParsedMealItems(const [
        ParsedMealItem(query: 'milk', unit: 'ml'),
      ]);

      expect(result.items.single.unit, isNull);
      expect(result.items.single.quantity, isNull);
      expect(result.errors, isEmpty);
    });

    test('a non-finite quantity is dropped, not carried into the row', () {
      // Both bounds are false for NaN, so without an explicit check it
      // survives validation and renders as the literal text "NaN".
      // `double.tryParse('NaN')` returns NaN, so a model answering with
      // that string is all it takes to get here.
      final result = validateParsedMealItems(const [
        ParsedMealItem(query: 'toast', quantity: double.nan, unit: 'g'),
        ParsedMealItem(query: 'milk', quantity: double.infinity, unit: 'ml'),
        ParsedMealItem(
          query: 'flour',
          quantity: double.negativeInfinity,
          unit: 'g',
        ),
      ]);

      expect(result.items, hasLength(3));
      for (final item in result.items) {
        expect(
          item.quantity,
          isNull,
          reason: '${item.query} kept a non-finite',
        );
      }
      expect(result.errors, isEmpty);
    });

    test('a non-finite quantity takes its unit with it', () {
      // The sanitized quantity is what the unit hangs off. Reading the raw
      // value would leave `g` beside a null quantity — the very state the
      // unit-dropping rule above exists to prevent.
      final result = validateParsedMealItems(const [
        ParsedMealItem(query: 'toast', quantity: double.nan, unit: 'g'),
      ]);

      expect(result.items.single.quantity, isNull);
      expect(result.items.single.unit, isNull);
    });

    test('trims the query so a padded name still reaches the search', () {
      final result = validateParsedMealItems(const [
        ParsedMealItem(query: '  toast  '),
      ]);

      expect(result.items.single.query, 'toast');
    });

    test('an empty list is not an error', () {
      final result = validateParsedMealItems(const []);

      expect(result.items, isEmpty);
      expect(result.errors, isEmpty);
      expect(result.hasErrors, isFalse);
    });
  });

  group('scripts without spaces between words (#623)', () {
    // Chinese, Japanese and Korean write a number flush against the thing
    // it counts. The parser found quantities by looking for whitespace, so
    // none of this parsed at all — including weights written with the very
    // Latin unit symbols the placeholder used to demonstrate.
    test('a count reads even with no space after it', () {
      final result = parseMealText('2个鸡蛋');

      expect(result.items.single.quantity, 2);
      // The counter stays on the query. `resolver_relevance` matches CJK by
      // character bigrams, so `个鸡蛋` still finds `鸡蛋` — which is why no
      // list of measure words is needed.
      expect(result.items.single.query, contains('鸡蛋'));
    });

    test('a Latin unit symbol works without a space', () {
      final result = parseMealText('100g吐司');

      expect(result.items.single.query, '吐司');
      expect(result.items.single.quantity, 100);
      expect(result.items.single.unit, 'g');
    });

    test('pounds are extracted, not stranded in the food name', () {
      // `lb` was normalizable but not extractable, so `2 lb chicken` sent
      // "lb chicken" to the food search with the amount as a bare count.
      final result = parseMealText('2 lb chicken').items.single;

      expect(result.query, 'chicken');
      expect(result.quantity, closeTo(907.18, 0.01));
      expect(result.unit, 'g');
    });

    test('lb is matched before the single-letter l', () {
      // Alternation order matters: `l` first would match the `l` of `lb`
      // and leave a stray `b` on the food name.
      expect(parseMealText('1 lb mince').items.single.query, 'mince');
      expect(parseMealText('1 l milk').items.single.quantity, 1000);
    });

    test('the Han forms of gram and millilitre are units', () {
      final grams = parseMealText('100克吐司').items.single;
      expect(grams.query, '吐司');
      expect(grams.quantity, 100);
      expect(grams.unit, 'g');

      final millis = parseMealText('200毫升牛奶').items.single;
      expect(millis.quantity, 200);
      expect(millis.unit, 'ml');
    });

    test('the Han kilogram and litre convert like kg and l', () {
      expect(parseMealText('1千克面粉').items.single.quantity, 1000);
      expect(parseMealText('1升水').items.single.unit, 'ml');
      expect(parseMealText('1升水').items.single.quantity, 1000);
    });

    test('a full line splits into its items', () {
      final result = parseMealText('2个鸡蛋，200ml牛奶，黑咖啡');

      expect(result.items, hasLength(3));
      expect(result.items[1].quantity, 200);
      expect(result.items[1].unit, 'ml');
      expect(result.items[2].quantity, isNull);
    });

    test('a trailing quantity works without a space too', () {
      expect(parseMealText('鸡蛋2').items.single.quantity, 2);
    });

    test('Latin parsing is unchanged by the script boundary', () {
      // The boundary rule touches the same regex the #616 backtracking bug
      // lived in, so the cases that bug produced are re-checked here.
      expect(parseMealText('100g toast').items.single.query, 'toast');
      expect(parseMealText('2 chicken breasts').items.single.quantity, 2);
      expect(parseMealText('1,5 l Milch').items.single.quantity, 1500);
      expect(parseMealText('toast 100g').items.single.unit, 'g');
      // Still not a unit, so still not a quantity.
      expect(parseMealText('100xyz Toast').items.single.quantity, isNull);
    });
  });

  group('a Japanese food that ends in a long vowel', () {
    // `ー` belongs to no single script, so it was no letter of an unspaced
    // one: `トースト100g` lost nothing and `バター10g` lost its amount.
    void reads(String line, String query, double quantity, String? unit) =>
        test('$line is $quantity ${unit ?? 'of'} $query', () {
          final result = parseMealText(line);

          expect(result.errors, isEmpty);
          expect(result.items.single.query, query);
          expect(result.items.single.quantity, quantity);
          expect(result.items.single.unit, unit);
        });

    reads('バター10g', 'バター', 10, 'g');
    reads('コーヒー200ml', 'コーヒー', 200, 'ml');
    reads('コーヒー1.5l', 'コーヒー', 1500, 'ml');
    reads('手作りくっきー3', '手作りくっきー', 3, null);
    reads('10gバター', 'バター', 10, 'g');
    reads('200mlコーヒー', 'コーヒー', 200, 'ml');
    reads('コーヒー2', 'コーヒー', 2, null);
    reads('2コーヒー', 'コーヒー', 2, null);
    // Half-width, where the voicing marks are characters of their own.
    reads('ﾊﾞﾀｰ10g', 'ﾊﾞﾀｰ', 10, 'g');
    reads('ｺｰﾋｰ200ml', 'ｺｰﾋｰ', 200, 'ml');
    reads('ﾋﾞｰﾙﾊﾞｰ2', 'ﾋﾞｰﾙﾊﾞｰ', 2, null);
    reads('ﾀﾏｺﾞ2', 'ﾀﾏｺﾞ', 2, null);
    reads('ｽｰﾌﾟ200ml', 'ｽｰﾌﾟ', 200, 'ml');

    test('each item of a line keeps its own amount', () {
      final result = parseMealText('バター10g、コーヒー200ml');

      expect(result.items.map((i) => (i.query, i.quantity, i.unit)), [
        ('バター', 10, 'g'),
        ('コーヒー', 200, 'ml'),
      ]);
    });

    test('an amount out of bounds is refused, not left in the name', () {
      expect(
        parseMealText('バター0g').errors.single,
        const QuantityTooSmallError(1),
      );
      expect(
        parseMealText('バター11kg').errors.single,
        const QuantityTooLargeError(1, 10000),
      );
    });

    test('the amount is stated, for a model that reports it', () {
      expect(textStatesAUnit('コーヒー200ml'), isTrue);

      final item = validateParsedMealItems(const [
        ParsedMealItem(query: 'コーヒー', quantity: 200, unit: 'ml'),
      ], statedIn: 'コーヒー200mlとパン').items.single;
      expect(item.unit, 'ml');
      expect(item.unitUnconfirmed, isFalse);
    });

    // The whole line is the name, and no amount is read out of it.
    for (final line in [
      // A dash or a minus sign after the food is no long vowel.
      'バター-10g',
      'バター–10g',
      'バター—10g',
      'バター−10g',
      'バター－10g',
      'トースト–100g',
      'トースト−100g',
      // Ranges, also with the long vowel mark typed as the dash.
      '100-200gバター',
      'バター100-200g',
      'バター100–200g',
      'バター100〜200g',
      '100ー200g',
      'バター100ー200g',
      '10gー20gバター',
      // Names with a number in them.
      'セブン7アップ',
      'C1000レモン',
      'コーヒーB12',
      'オレンジジュース100%',
      'ー10g',
      // Thai is written without spaces too, but was never read as such.
      'ข้าว200g',
    ]) {
      test('$line is a name', () {
        final result = parseMealText(line);

        expect(result.errors, isEmpty);
        expect(result.items.single.query, line);
        expect(result.items.single.quantity, isNull);
        expect(result.items.single.unit, isNull);
      });
    }

    test('a minus sign after any other food is still refused', () {
      expect(
        parseMealText('トースト-100g').errors.single,
        const QuantityTooSmallError(1),
      );
    });

    reads('鸡蛋2', '鸡蛋', 2, null);
    reads('100克吐司', '吐司', 100, 'g');
    reads('ข้าว 200g', 'ข้าว', 200, 'g');
  });

  group('a piece counter after the number', () {
    // Korean and Japanese put the food first: `계란 2개`, `卵2個`. The counter
    // stood between the number and the end, so the amount stayed in the name.
    void reads(String line, String query, double quantity) =>
        test('$line is $quantity of $query', () {
          final result = parseMealText(line);

          expect(result.errors, isEmpty);
          expect(result.items.single.query, query);
          expect(result.items.single.quantity, quantity);
          expect(result.items.single.unit, isNull);
        });

    reads('계란 2개', '계란', 2);
    reads('계란2개', '계란', 2);
    reads('계란 2 개', '계란', 2);
    reads('卵2個', '卵', 2);
    reads('卵２個', '卵', 2);
    reads('バター2個', 'バター', 2);
    reads('鸡蛋2个', '鸡蛋', 2);
    reads('雞蛋 2個', '雞蛋', 2);
    reads('사과 1.5개', '사과', 1.5);
    // A bare `牛乳1/2` is a kind of milk, but the counter makes it an amount.
    reads('사과 1/2개', '사과', 0.5);
    reads('りんご½個', 'りんご', 0.5);

    test('the Korean and Japanese examples read as three foods', () {
      for (final (line, foods) in [
        ('계란 2개, 토스트 100g, 블랙커피', ['계란', '토스트', '블랙커피']),
        ('卵2個、トースト100g、ブラックコーヒー', ['卵', 'トースト', 'ブラックコーヒー']),
      ]) {
        final result = parseMealText(line);

        expect(result.errors, isEmpty);
        expect(result.items.map((i) => i.query), foods);
        expect(result.items.map((i) => (i.quantity, i.unit)), [
          (2, null),
          (100, 'g'),
          (null, null),
        ]);
      }
    });

    test('a count out of bounds is refused, not left in the name', () {
      expect(
        parseMealText('계란 0개').errors.single,
        const QuantityTooSmallError(1),
      );
      expect(
        parseMealText('卵10001個').errors.single,
        const QuantityTooLargeError(1, 10000),
      );
    });

    test('a count states no weight or volume', () {
      expect(textStatesAUnit('계란 2개'), isFalse);
      expect(textStatesAUnit('卵2個'), isFalse);
    });

    // The whole line is the name, and no amount is read out of it.
    for (final line in [
      // The counter alone, a range, and a pack of ten.
      '계란 개',
      '계란 2-3개',
      '卵2〜3個',
      '계란 10개입',
      '卵10個入り',
    ]) {
      test('$line is a name', () {
        final result = parseMealText(line);

        expect(result.errors, isEmpty);
        expect(result.items.single.query, line);
        expect(result.items.single.quantity, isNull);
      });
    }
  });

  group('full-width digits and units', () {
    // What a Japanese keyboard types unless told otherwise.
    void reads(String line, String query, double quantity, String? unit) =>
        test('$line is $quantity ${unit ?? 'of'} $query', () {
          final result = parseMealText(line);

          expect(result.errors, isEmpty);
          expect(result.items.single.query, query);
          expect(result.items.single.quantity, quantity);
          expect(result.items.single.unit, unit);
        });

    reads('バター１０ｇ', 'バター', 10, 'g');
    reads('トースト１００ｇ', 'トースト', 100, 'g');
    reads('１０ｇバター', 'バター', 10, 'g');
    reads('コーヒー２００ＭＬ', 'コーヒー', 200, 'ml');
    reads('１．５ｌコーヒー', 'コーヒー', 1500, 'ml');
    reads('コーヒー２', 'コーヒー', 2, null);
    reads('コーヒー　２', 'コーヒー', 2, null);
    reads('バター１0g', 'バター', 10, 'g');
    // The name stays as it was typed.
    reads('ＢＩＧチョコ１００ｇ', 'ＢＩＧチョコ', 100, 'g');
    reads('２ＢＩＧチョコ用バター２ｇ', '２ＢＩＧチョコ用バター', 2, 'g');

    for (final line in [
      'ビタミンＢ１２',
      'オレンジジュース１００％',
      '牛乳１／２',
      'バター１００－２００ｇ',
      'バター１００〜２００ｇ',
      'トースト－１００ｇ',
    ]) {
      test('$line is a name', () {
        final result = parseMealText(line);

        expect(result.errors, isEmpty);
        expect(result.items.single.query, line);
        expect(result.items.single.quantity, isNull);
      });
    }

    test('a full-width comma still separates', () {
      final result = parseMealText('バター１０ｇ，コーヒー２');

      expect(result.items.map((i) => i.quantity), [10, 2]);
    });

    test('zero is refused', () {
      expect(
        parseMealText('バター０ｇ').errors.single,
        const QuantityTooSmallError(1),
      );
    });

    test('a model that reports the amount keeps its unit', () {
      List<ParsedMealItem> reply(double quantity, String line) =>
          validateParsedMealItems([
            ParsedMealItem(query: 'food', quantity: quantity, unit: 'g'),
          ], statedIn: line).items;

      expect(reply(10, 'パンとバター１０ｇ').single.unit, 'g');
      expect(reply(20, 'パンとバター１０ｇ').single.unit, isNull);
      expect(reply(20, 'パンとバター１０ｇ').single.unitUnconfirmed, isTrue);
    });

    test('a share is no count, whatever its width', () {
      final item = validateParsedMealItems(const [
        ParsedMealItem(query: 'food', quantity: 100),
      ], statedIn: '果汁１００％ジュース２００ｍｌ').items.single;

      expect(item.unitUnconfirmed, isTrue);
    });
  });

  group('a weight or volume is held against the line it came from (#1759)', () {
    ParsedMealItem check(
      String line,
      double? quantity,
      String? unit, {
      List<ParsedMealItem> others = const [],
    }) => validateParsedMealItems([
      ParsedMealItem(query: 'food', quantity: quantity, unit: unit),
      ...others,
    ], statedIn: line).items.first;

    void kept(String line, (double, String) reply, (double, String) expected) =>
        test('"$line" confirms ${reply.$1} ${reply.$2}', () {
          final item = check(line, reply.$1, reply.$2);

          expect(item.unit, expected.$2);
          expect(item.quantity, closeTo(expected.$1, 0.001));
          expect(item.unitUnconfirmed, isFalse);
        });

    // The number stays, for the user to put a unit to.
    void held(String line, double quantity, String? unit) =>
        test('"$line" does not confirm $quantity $unit', () {
          final item = check(line, quantity, unit);

          expect(item.unit, isNull);
          expect(item.quantity, quantity);
          expect(item.unitUnconfirmed, isTrue);
        });

    void plainCount(String line, double quantity, String? unit) =>
        test('"$line" leaves $quantity $unit a plain count', () {
          final item = check(line, quantity, unit);

          expect(item.unit, isNull);
          expect(item.quantity, quantity);
          expect(item.unitUnconfirmed, isFalse);
        });

    List<bool> marks(String line, List<(double, String?)> reply) =>
        validateParsedMealItems([
          for (final (quantity, unit) in reply)
            ParsedMealItem(query: 'food', quantity: quantity, unit: unit),
        ], statedIn: line).items.map((i) => i.unitUnconfirmed).toList();

    group('the stated amount, in the stated unit', () {
      kept('100g Toast', (100, 'g'), (100, 'g'));
      kept('Toast 100 g', (100, 'G'), (100, 'g'));
      kept('1,5 l Milch', (1.5, 'l'), (1500, 'ml'));
      kept('2 Eier,100g Toast', (100, 'g'), (100, 'g'));
      kept('200 g rice and 100 g chicken', (100, 'g'), (100, 'g'));
      kept('100克吐司', (100, 'g'), (100, 'g'));
      kept('100g吐司', (100, 'g'), (100, 'g'));
      kept('1升牛奶', (1000, 'ml'), (1000, 'ml'));
      kept('100g toast', (100, 'g/ml'), (100, 'g/ml'));
    });

    group('the stated amount, in the middle of a phrase', () {
      kept('a cup of coffee with 50 ml milk', (50, 'ml'), (50, 'ml'));
      kept('zwei Eier, 1 Apfel und 200 g Joghurt', (200, 'g'), (200, 'g'));
      kept('ein Glas Milch und 100g Toast', (100, 'g'), (100, 'g'));
      held('ein Glas Milch und 100g Toast', 1, 'l');
      // Joined to the word it describes, as English and German write it.
      kept('a 12-oz steak with salad', (12, 'oz'), (12, 'oz'));
      kept('eine 330-ml-Dose Cola', (330, 'ml'), (330, 'ml'));
      kept('eine 0,5-l-Flasche Wasser', (0.5, 'l'), (500, 'ml'));
      kept('2 x 330-ml cans of cola', (660, 'ml'), (660, 'ml'));
      held('2 x 330-ml cans of cola', 330, 'ml');
      held('eine 330-ml-Dose Cola', 330, null);
    });

    group('the same amount, converted by the model', () {
      kept('2 kg potatoes', (2000, 'g'), (2000, 'g'));
      kept('500 g flour', (0.5, 'kg'), (500, 'g'));
      kept('1.1 kg flour', (1100, 'g'), (1100, 'g'));
      kept('1,5 l Milch', (1500, 'ml'), (1500, 'ml'));
      kept('1 lb mince', (16, 'oz'), (16, 'oz'));
      kept('1 lb mince', (454, 'g'), (454, 'g'));
      kept('1 oz cheese', (28, 'g'), (28, 'g'));
      // How a drink is written in the US.
      kept('12 oz cola', (12, 'fl.oz'), (12, 'fl.oz'));
      kept('12 fl oz cola, 100g chips', (12, 'fl.oz'), (12, 'fl.oz'));
      kept('12 fl. oz. cola, 100g chips', (12, 'fl.oz'), (12, 'fl.oz'));
    });

    group('three digits after a separator are thousands of a small unit', () {
      kept('1,000 g flour', (1000, 'g'), (1000, 'g'));
      kept('1.500 g Mehl', (1500, 'g'), (1500, 'g'));
      kept('1.500 kg Mehl', (1.5, 'kg'), (1500, 'g'));
      kept('0,125 l Wein, 100g Brot', (125, 'ml'), (125, 'ml'));
      held('1,000 ml milk', 1, 'ml');
    });

    group('an amount the line does not state', () {
      held('ein Glas Milch, 100g Toast', 1, 'l');
      held('a pint of beer, 100g peanuts', 1, 'fl.oz');
      // Right number, wrong unit, and the other way round.
      held('100g toast, 2 eggs', 100, 'ml');
      held('100g toast, 2 eggs', 2, 'g');
      held('100g toast', 101, 'g');
      held('2 kg potatoes', 2, 'g');
      held('12 fl oz cola, 100g chips', 12, 'oz');
      held('2 lemons, 100g toast', 2, 'l');
      held('vitamin B12 g, 100g toast', 12, 'g');
    });

    group('an amount in words', () {
      held('two kg potatoes', 2, 'kg');
      held('two kg potatoes', 2000, 'g');
      held('half a litre of milk', 0.5, 'l');
      held('half a litre of milk', 500, 'ml');
      held('ein Glas Milch', 1, 'l');
      held('two kg potatoes, 100g toast', 2, 'kg');
      // Not 2 l, and not 5 l.
      held('1/2 l Milch, 100g Toast', 2, 'l');
      held('.5 l milk, 100g toast', 5, 'l');
    });

    group('a multiplied amount is the product', () {
      kept('beer 3 x 330 ml', (990, 'ml'), (990, 'ml'));
      kept('beer 3x330ml, 100g chips', (0.99, 'l'), (990, 'ml'));
      kept('beer 3 × 0,33 l', (990, 'ml'), (990, 'ml'));
      kept('beer 330 ml x 3, 100g chips', (990, 'ml'), (990, 'ml'));
      held('3 x 330 ml beer', 3, 'ml');
      held('beer 3 x 330 ml', 3, 'ml');
      held('beer 3 x 330 ml', 330, 'ml');
      held('beer 330 ml x 3, 100g chips', 330, 'ml');
      held('drei x 330 ml Bier, 100g Chips', 330, 'ml');
      // Two factors are one more than is read.
      held('beer 2 x 3 x 100 ml', 300, 'ml');
      held('beer 330 ml x 3 x 2, 100g chips', 990, 'ml');
      held('beer 2 x 330 ml x 3, 100g chips', 660, 'ml');
      held('3x Cola 330 ml', 330, 'ml');
      held('Cola 330 ml (3x), 100g chips', 330, 'ml');
      // The factor of one amount says nothing about another.
      kept('2 x 100 g pasta and 2 g salt', (2, 'g'), (2, 'g'));
      kept('2 g salt and 2 x 100 g pasta', (2, 'g'), (2, 'g'));
      kept('2 x 100 g pasta and 2 g salt', (200, 'g'), (200, 'g'));
      held('3x Cola 330 ml and 2 g salt', 330, 'ml');
      held('drei x 330 ml Bier und 2 g Salz', 330, 'ml');
      kept('drei x 330 ml Bier und 2 g Salz', (2, 'g'), (2, 'g'));
      // The x of a name multiplies nothing.
      kept('Twix 50 g', (50, 'g'), (50, 'g'));
    });

    group('a unit outside the list', () {
      for (final unit in [
        'grams',
        'Gramm',
        'gr',
        'gms',
        'mls',
        'kilograms',
        'Liter',
        'litres',
        'cl',
        'dl', //
        'lbs', 'ounces', 'fl oz', ' kg ', 'г', 'мл', 'літр', 'литр', //
        'centi', '公克', 'chili', 'kiló', 'kila', 'дл', 'decylitry', //
        'fluid ounces',
        'funty',
        'унции',
        'фунта',
        'libbre',
        'etti',
        'libras',
        'onzas', //
        'ons', 'lt', 'deka', 'font', 'uncia', '公斤', 'mg', 'deci', 'dcl',
      ]) {
        held('two $unit of something', 2, unit);
      }
      // Words for one of something. What the reply counts is right.
      for (final unit in [
        'flask',
        'Glas',
        'cups',
        'serving',
        'slice',
        'glass',
        'EL',
        'pint',
        'bunch', //
      ]) {
        plainCount('zwei $unit', 2, unit);
      }
    });

    group('a number the reply took out of a stated amount', () {
      held('a cup of coffee with 50 ml milk', 50, null);
      held('100g toast', 100, null);
      held('100g toast', 100, 'serving');
      held('3 x 330 ml beer', 3, null);
      held('3 x 330 ml beer', 330, null);
      held('3 x 330 ml beer', 990, null);
      held('drei x 330 ml Bier', 330, null);

      test('but not a count of the same size as a reported amount', () {
        final item = check(
          '2 eggs, 2 kg potatoes',
          2,
          null,
          others: const [
            ParsedMealItem(query: 'potatoes', quantity: 2, unit: 'kg'),
          ],
        );

        expect(item.quantity, 2);
        expect(item.unitUnconfirmed, isFalse);
      });
    });

    // The prompt tells a model to leave out a unit it has no name for.
    group('a measure the reply gave no unit for', () {
      held('2 dl milk, 100g toast', 2, null);
      held('500 grams of rice', 500, null);
      held('200 г сиру', 200, null);
      held('20 dag szynki', 20, null);
      held('两升牛奶', 2, null);
      held('two kg potatoes', 2, null);
      held('zwei Pfund Kartoffeln', 2, null);
      held('12 fluid ounces cola', 12, null);
      held('2 chili patate', 2, null);
      held('1/2 l Milch', 0.5, null);
      held('½ l Milch', 0.5, null);
      held('2 kg potatoes', 2000, null);
      // Words that only start like a unit.
      plainCount('two flour tortillas', 2, null);
      plainCount('two uncooked eggs', 2, null);
      plainCount('two lite beers', 2, null);
      plainCount('two graham crackers', 2, null);
      plainCount('zwei Dekadentes', 2, null);
      // Chocolate, not a gram of anything.
      plainCount('两巧克力', 2, null);
      plainCount("due uova con l'olio", 2, null);

      test('beside a count written in digits', () {
        final items = validateParsedMealItems(const [
          ParsedMealItem(query: 'Kartoffeln', quantity: 2),
          ParsedMealItem(query: 'Eier', quantity: 3),
        ], statedIn: 'zwei Pfund Kartoffeln und 3 Eier').items;

        expect(items.map((i) => i.unitUnconfirmed), [true, false]);
      });

      test('beside a count of the same size', () {
        // Nothing tells the two apart.
        final items = validateParsedMealItems(const [
          ParsedMealItem(query: 'potatoes', quantity: 2),
          ParsedMealItem(query: 'eggs', quantity: 2),
        ], statedIn: 'two kg potatoes, 2 eggs').items;

        expect(items.map((i) => i.unitUnconfirmed), [true, true]);
      });

      test('but not when the reply did name the weight', () {
        final items = validateParsedMealItems(const [
          ParsedMealItem(query: 'potatoes', quantity: 2, unit: 'kg'),
          ParsedMealItem(query: 'eggs', quantity: 3),
        ], statedIn: 'two kg potatoes, three eggs').items;

        expect(items.map((i) => i.unitUnconfirmed), [true, false]);
      });
    });

    group('a unit written out, beside one the parser reads', () {
      kept('1 Liter Milch, 100g Toast', (1, 'l'), (1000, 'ml'));
      kept('500 grams of rice, 100g chicken', (500, 'g'), (500, 'g'));
      kept('200 г сиру, 100g toast', (200, 'g'), (200, 'g'));
      kept('2 dl milk, 100g toast', (200, 'ml'), (200, 'ml'));
      kept('20 dag szynki, 100g toast', (200, 'g'), (200, 'g'));
      kept('1 pound of mince, 100g toast', (1, 'lb'), (453.59237, 'g'));
      kept('12 oz cola', (355, 'ml'), (355, 'ml'));
      kept('2 Pfund Mehl, 100g Toast', (1000, 'g'), (1000, 'g'));
      // Not the same in every country: nothing to compare with.
      held('2 libras de harina, 100g pan', 920, 'g');
    });

    group('an amount the parser cannot read, at the edge of its part', () {
      kept('500 grams of rice', (500, 'g'), (500, 'g'));
      kept('Reis 500 Gramm', (0.5, 'kg'), (500, 'g'));
      kept('1 Liter Milch', (1, 'l'), (1000, 'ml'));
      kept('200 г сиру', (200, 'g'), (200, 'g'));
      kept('1公斤土豆', (1, 'kg'), (1000, 'g'));
      kept('2 lbs mince', (2, 'lb'), (907.18474, 'g'));
      kept('12 fl oz cola', (12, 'fl.oz'), (12, 'fl.oz'));
      kept('12 fluid ounces cola', (12, 'fl.oz'), (12, 'fl.oz'));
      kept('½ l Milch', (0.5, 'l'), (500, 'ml'));
      kept('1/2 l Milch', (500, 'ml'), (500, 'ml'));
      kept('1½ l Milch', (1.5, 'l'), (1500, 'ml'));
      kept('1 1/2 l Milch', (1.5, 'l'), (1500, 'ml'));
      kept('3 x 1/2 l Bier', (1.5, 'l'), (1500, 'ml'));
      held('1 1/2 l Milch', 0.5, 'l');
      held('1 ½ l Milch', 0.5, 'l');
      held('1/0 l Milch', 1, 'l');
      // The reply's unit may be spelled as in the line.
      kept('500 grams of rice', (500, 'grams'), (500, 'g'));
    });

    group('a pack size is not the total', () {
      held('2 Dosen Cola 330 ml, 100g Chips', 330, 'ml');
      held('Cola 330 ml, 2 Joghurt 150 g', 150, 'g');
      held('2xBier 0,5 l', 0.5, 'l');
      held('3xCola 330 ml', 330, 'ml');
      held('100g chips, 3瓶330毫升啤酒', 330, 'ml');
      held('1/2 Pizza 500 g', 500, 'g');
      held('6 Dosen Bier 500 Milliliter', 500, 'ml');
      // One of it is all of it, and these are no counts.
      kept('ein Ei, Milch 1 Glas 200 ml', (200, 'ml'), (200, 'ml'));
      kept('Joghurt 3,5% 200 g', (200, 'g'), (200, 'g'));
      kept('2 % milk 200 ml, 100g toast', (200, 'ml'), (200, 'ml'));
      kept('7up 330 ml', (330, 'ml'), (330, 'ml'));
      kept('rice 100-150 g, 20g butter', (150, 'g'), (150, 'g'));
      // A count in words is not seen, however the unit is spelled.
      kept('two 500 g packs of rice', (500, 'g'), (500, 'g'));
      kept('two 500 grams packs of rice', (500, 'g'), (500, 'g'));

      test('but a count another row reports is no pack', () {
        expect(marks('200 g ham with 2 eggs', [(200, 'g'), (2, null)]), [
          false,
          false,
        ]);
        expect(
          marks('200 g ham with 2 eggs, 2 apples', [
            (200, 'g'),
            (2, null),
            (2, null),
          ]),
          [false, false, false],
        );
      });

      test('and a row reports one count, not every count of that size', () {
        expect(marks('2xBier 0,5 l, 2 Eier', [(0.5, 'l'), (2, null)]), [
          true,
          false,
        ]);
        expect(marks('2 Dosen Cola 330 ml, 2 Eier', [(330, 'ml'), (2, null)]), [
          true,
          false,
        ]);
      });

      test('nor does a row whose number lost its unit report it', () {
        expect(
          marks('2 dl milk, 2 Dosen Cola 330 ml', [(2, null), (330, 'ml')]),
          [true, true],
        );
        expect(
          marks('2 dl milk, 200 g ham with 2 eggs', [
            (200, 'ml'),
            (200, 'g'),
            (2, null),
          ]),
          [false, false, false],
        );
      });

      test('and it backs no row, beside the same amount on its own', () {
        const line = '2 Dosen Cola 330 ml, 330 ml Sprite';

        expect(marks(line, [(330, 'ml'), (330, 'ml')]), [true, true]);
        expect(marks(line, [(660, 'ml'), (330, 'ml')]), [true, false]);
      });

      test('nor is it a count, with an x before it', () {
        const line = '2 Dosen x 330 ml Cola';

        expect(marks(line, [(330, null)]), [true]);
        expect(marks(line, [(330, 'ml')]), [true]);
        expect(marks('$line, 100g Chips', [(330, null), (100, 'g')]), [
          true,
          false,
        ]);
      });
    });

    group('a Cyrillic multiplier', () {
      kept('3 х 330 мл пива', (990, 'ml'), (990, 'ml'));
      held('3 х 330 мл пива', 330, 'ml');
      held('три х 330 мл пива, 100g хлеба', 330, 'ml');
    });

    group('another number does not excuse a dropped unit', () {
      held('2 dl milk 2%', 2, null);
      held('2 dl Rahm für 2 Personen', 2, null);
      held('2-3 dl milk', 2, null);
      held('2-3 dl milk', 2.5, null);

      test('nor does a made-up unit of the other kind', () {
        expect(
          marks('two kg potatoes, ein Glas Milch', [(2, null), (1, 'l')]),
          [true, true],
        );
      });

      test('and nothing is missing where every amount is reported', () {
        expect(
          marks('100g toast, 200 g rice, two eggs', [
            (100, 'g'),
            (200, 'g'),
            (2, null),
          ]),
          [false, false, false],
        );
      });
    });

    group('part of an amount in two units is not all of it', () {
      held('1 kg 200 g potatoes, 100g toast', 1000, 'g');
      held('1 kg 200 g potatoes, 100g toast', 200, 'g');
      held('1kg 200g potatoes, 100g toast', 1, 'kg');
      held('mince 1 lb 4 oz', 4, 'oz');

      test('but both in rows of their own are', () {
        expect(marks('Cola 1 l 330 ml, 100g toast', [(1, 'l'), (330, 'ml')]), [
          false,
          false,
        ]);
      });

      test('nor beside the same amount on its own', () {
        const line = '1 kg 200 g potatoes, 200 g quark';

        expect(marks(line, [(200, 'g'), (200, 'g')]), [true, true]);
        expect(marks(line, [(1000, 'g'), (200, 'g')]), [true, false]);
        expect(marks(line, [(1200, 'g'), (200, 'g')]), [true, false]);
      });

      // Two foods, or the same amount again.
      kept('potatoes 1 kg (1000 g), 100g toast', (1000, 'g'), (1000, 'g'));
      kept('protein bar 60 g 20 g protein, 100g toast', (60, 'g'), (60, 'g'));
      kept('200 g rice with 50 ml milk, 100g toast', (200, 'g'), (200, 'g'));
    });

    group('a unit of one letter after a number in words', () {
      held('two l milk', 2, null);
      held('Milch zwei l', 2, null);
      held('два л молока', 2, null);

      test('but not in a name, nor beside a count that is stated', () {
        expect(marks("l'olio, Menü L", [(1, null), (1, null)]), [false, false]);
        expect(marks('2 cola l', [(2, null)]), [false]);
      });
    });

    test('the same weight in two units is stated twice', () {
      expect(marks('1 kg rice, 1000 g flour', [(1000, 'g'), (1000, null)]), [
        false,
        true,
      ]);
    });

    test('a very long line is checked quickly', () {
      final watch = Stopwatch()..start();
      expect(marks('100g toast${' ' * 20000}with jam', [(100, 'g')]), [false]);
      expect(marks('100g toast, ${'1' * 20000}', [(100, 'g')]), [false]);
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('a number too long for an integer breaks nothing', () {
      final long = '1' * 25;
      for (final number in ['$long/2', '1/$long', '$long 1/2', '$long½']) {
        expect(marks('100g toast, $number', [(100, 'g')]), [false]);
        expect(marks('$number g toast', [(100, 'g')]), [true]);
      }
      // Too long for a double as well, and so no amount at all.
      final longer = '1' * 400;
      for (final number in [longer, '$longer/2', '$longer/$longer']) {
        expect(marks('100g toast, $number', [(100, 'g')]), [false]);
        expect(marks('$number g toast', [(100, 'g')]), [true]);
      }
    });

    group('what one of a unit is', () {
      kept('500 mg Salz', (0.5, 'g'), (0.5, 'g'));
      kept('1,250 mg Salz', (1.25, 'g'), (1.25, 'g'));
      kept('33 cl birra', (330, 'ml'), (330, 'ml'));
      kept('2 etti di prosciutto', (200, 'g'), (200, 'g'));
    });

    group('one stated amount backs one row', () {
      test('two rows, one amount: neither is certain', () {
        expect(marks('1 l Cola, ein Glas Milch', [(1, 'l'), (1, 'l')]), [
          true,
          true,
        ]);
        expect(marks('ein Glas Milch, 100g Toast', [(100, 'g'), (100, 'g')]), [
          true,
          true,
        ]);
      });

      test('two rows, the amount twice', () {
        expect(marks('100g ham, 100g toast', [(100, 'g'), (100, 'g')]), [
          false,
          false,
        ]);
        expect(marks('2 kg rice, 2000 g flour', [(2, 'kg'), (2000, 'g')]), [
          false,
          false,
        ]);
      });

      test('the second amount came back without its unit', () {
        expect(marks('100g ham, 100g toast', [(100, 'g'), (100, null)]), [
          false,
          true,
        ]);
      });
    });

    group('no unit anywhere is as before', () {
      plainCount('2 eggs', 2, null);
      plainCount('zwei Eier und drei Scheiben Brot', 3, null);
      plainCount('2 large eggs', 2, null);
      plainCount('2 eggs, 100g toast', 2, null);

      test('no amount at all', () {
        final item = check('coffee with 50 ml milk', null, null);

        expect(item.quantity, isNull);
        expect(item.unitUnconfirmed, isFalse);
      });
    });

    group('a broken reply', () {
      test('a unit with no number has nothing to check', () {
        for (final quantity in [null, double.nan, double.infinity]) {
          final item = check('ein Glas Milch', quantity, 'l');

          expect(item.quantity, isNull);
          expect(item.unit, isNull);
          expect(item.unitUnconfirmed, isFalse);
        }
      });

      test('an out-of-range number is still refused', () {
        final result = validateParsedMealItems(const [
          ParsedMealItem(query: 'a', quantity: 0, unit: 'g'),
          ParsedMealItem(query: 'b', quantity: 15, unit: 'kg'),
          ParsedMealItem(query: 'c', quantity: 20000, unit: 'g'),
        ], statedIn: '0 g a, 15 kg b, twenty kg c');

        expect(result.items, isEmpty);
        expect(result.errors, const [
          QuantityTooSmallError(1),
          QuantityTooLargeError(2, 10000),
          QuantityTooLargeError(3, 10000),
        ]);
      });

      test('an empty line confirms nothing', () {
        expect(check('', 2, 'kg').unitUnconfirmed, isTrue);
      });
    });

    test('the portion stays beside a dropped unit', () {
      final item = validateParsedMealItems(const [
        ParsedMealItem(query: 'rice', quantity: 2, unit: 'kg', portion: 'bag'),
      ], statedIn: 'two kg bag of rice').items.single;

      expect(item.portion, 'bag');
      expect(item.unitUnconfirmed, isTrue);
    });

    test('without a line, as for a photo, nothing is marked', () {
      final items = validateParsedMealItems(const [
        ParsedMealItem(query: 'milk', quantity: 1, unit: 'l'),
        ParsedMealItem(query: 'rice', quantity: 2, unit: 'grams'),
        ParsedMealItem(query: 'eggs', quantity: 2),
      ]).items;

      expect(items.map((i) => i.unitUnconfirmed), everyElement(isFalse));
      expect(items.map((i) => (i.quantity, i.unit)), [
        (1000, 'ml'),
        (2, 'g'),
        (2, null),
      ]);
    });
  });
}
