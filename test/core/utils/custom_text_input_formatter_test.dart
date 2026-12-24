import 'package:flutter/services.dart';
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
  });
}
