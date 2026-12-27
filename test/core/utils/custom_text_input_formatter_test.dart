import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';

void main() {
  /// What the field holds after [typed] replaces [old], run through every
  /// formatter `doubleOnly` returns, in order.
  String type(String old, String typed) {
    var value = TextEditingValue(text: typed);
    for (final formatter in CustomTextInputFormatter.doubleOnly()) {
      value = formatter.formatEditUpdate(TextEditingValue(text: old), value);
    }
    return value.text;
  }

  group('CustomTextInputFormatter.doubleOnly', () {
    test('drops a minus, a letter or a second separator', () {
      expect(type('120', '120-'), '120');
      expect(type('120', '-120'), '120');
      expect(type('12', '12a'), '12');
      expect(type('1.5', '1.5.'), '1.5');
      expect(type('1.5', '1.5,'), '1.5');
    });

    test('still takes digits, a comma or a period', () {
      expect(type('12', '120'), '120');
      expect(type('1', '1,'), '1.');
      expect(type('', '.5'), '.5');
      expect(type('1.25', ''), '');
    });

    test('still drops a third decimal', () {
      expect(type('1.25', '1.255'), '1.25');
    });

    test('drops a pasted range or grouped number whole', () {
      expect(type('5', '20-30'), '5');
      expect(type('5', '1,000.5'), '5');
      expect(type('5', '1 000'), '5');
    });

    test('takes a pasted number with spaces around it, without them', () {
      expect(type('', '12.5 '), '12.5');
      expect(type('', ' 12,5'), '12.5');
      expect(type('', '\u00a012\n'), '12');
      expect(type('12', '12 '), '12');
      expect(type('', ' '), '');
    });

    test('keeps the cursor behind the pasted digits', () {
      // " 12" pasted in front of the 5.
      final value = CustomTextInputFormatter.doubleOnly().fold(
        const TextEditingValue(
          text: ' 125',
          selection: TextSelection.collapsed(offset: 3),
        ),
        (value, formatter) => formatter.formatEditUpdate(
          const TextEditingValue(
            text: '5',
            selection: TextSelection.collapsed(offset: 0),
          ),
          value,
        ),
      );

      expect(value.text, '125');
      expect(value.selection, const TextSelection.collapsed(offset: 2));
    });

    // The food editor fills its fields with stored values, and not all of
    // them are text this formatter would take as typed.
    test('lets a stored value it would not take be deleted', () {
      expect(type('120-', '120'), '120');
      expect(type('-5.0', '-5.'), '-5.');
      expect(type('1e-7', '1e-'), '1e-');
      expect(type('12 oz/340 g', '12 oz/340 '), '12 oz/340 ');
      expect(
        type('3.3333333333333335', '3.333333333333333'),
        '3.333333333333333',
      );
      // From the middle, and a selected range.
      expect(
        type('3.3333333333333335', '.3333333333333335'),
        '.3333333333333335',
      );
      expect(type('12 oz/340 g', '340 g'), '340 g');
    });

    test('takes no new character into such a value', () {
      expect(
        type('3.3333333333333335', '3.33333333333333351'),
        '3.3333333333333335',
      );
      expect(type('120-', '120-5'), '120-');
      // A shorter text that is not the old one with a part removed.
      expect(type('1.255', '9.25a'), '1.255');
    });

    group('in a field filled with a long stored decimal', () {
      late TextEditingController controller;

      Future<void> pumpField(
        WidgetTester tester,
        String stored, {
        int maxDecimals = 2,
      }) async {
        controller = TextEditingController(text: stored);
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: TextField(
                controller: controller,
                inputFormatters: CustomTextInputFormatter.doubleOnly(
                  maxDecimals: maxDecimals,
                ),
              ),
            ),
          ),
        );
        await tester.showKeyboard(find.byType(TextField));
      }

      /// Replaces the characters from [start] to [end] with [typed], the way
      /// the keyboard reports it: the whole new text and the new cursor.
      Future<void> edit(
        WidgetTester tester,
        int start,
        int end,
        String typed,
      ) async {
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: controller.text.replaceRange(start, end, typed),
            selection: TextSelection.collapsed(offset: start + typed.length),
          ),
        );
        await tester.pump();
      }

      testWidgets('a deleted first digit can be typed again', (tester) async {
        await pumpField(tester, '13.333333333333334');

        await edit(tester, 0, 1, '');
        expect(controller.text, '3.333333333333334');

        await edit(tester, 0, 0, '2');
        expect(controller.text, '23.333333333333334');
        expect(controller.selection, const TextSelection.collapsed(offset: 1));
      });

      testWidgets('a selected digit can be typed over', (tester) async {
        await pumpField(tester, '13.333333333333334');

        await edit(tester, 0, 1, '2');
        expect(controller.text, '23.333333333333334');
      });

      testWidgets('the same holds with a limit of one decimal', (tester) async {
        await pumpField(tester, '13.25', maxDecimals: 1);

        await edit(tester, 0, 1, '2');
        expect(controller.text, '23.25');

        await edit(tester, 5, 5, '1');
        expect(controller.text, '23.25');
      });

      testWidgets('a further decimal, a minus and a second separator are '
          'refused', (tester) async {
        const stored = '13.333333333333334';
        await pumpField(tester, stored);

        // A decimal at the end and one among the others.
        await edit(tester, stored.length, stored.length, '5');
        expect(controller.text, stored);
        await edit(tester, 5, 5, '5');
        expect(controller.text, stored);

        await edit(tester, 0, 0, '-');
        expect(controller.text, stored);
        await edit(tester, stored.length, stored.length, '-');
        expect(controller.text, stored);

        await edit(tester, 1, 1, '.');
        expect(controller.text, stored);
        await edit(tester, stored.length, stored.length, ',');
        expect(controller.text, stored);

        // A decimal taken off the end does not come back either.
        await edit(tester, stored.length - 1, stored.length, '');
        await edit(tester, stored.length - 1, stored.length - 1, '4');
        expect(controller.text, '13.33333333333333');
      });
    });

    test('a unit behind a stored amount makes no room for decimals', () {
      expect(type('1.25 g', '1.255'), '1.25 g');
    });
  });
}
