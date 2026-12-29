import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/number_with_unit_formatter.dart';

void main() {
  final formatter = NumberWithUnitFormatter(['ккал', 'kcal']);
  const old = TextEditingValue(
    text: '18',
    selection: TextSelection.collapsed(offset: 1),
  );

  String edit(String text) =>
      formatter.formatEditUpdate(old, TextEditingValue(text: text)).text;

  test('a number passes, with or without the unit', () {
    for (final (text, number) in [
      ('', ''),
      ('1660', '1660'),
      ('1660.5', '1660.5'),
      ('1,660', '1,660'),
      ('.', '.'),
      ('1660 kcal', '1660'),
      ('1660kcal', '1660'),
      (' 1660\u00a0KCAL\n', '1660'),
      ('1660 ккал', '1660'),
      ('1660 ', '1660'),
    ]) {
      expect(edit(text), number, reason: '"$text"');
    }
  });

  test('anything else leaves the field as it was', () {
    for (final text in [
      '1600-1800',
      '1600\u20131800 kcal',
      '1600 1800',
      '1660 kJ',
      '1660 kcal (6945 kJ)',
      '1660 kcal/d',
      '1.6e3',
      '-1660',
      'kcal',
      ' ',
      '\u0661\u0662',
    ]) {
      expect(
        formatter.formatEditUpdate(old, TextEditingValue(text: text)),
        old,
        reason: '"$text"',
      );
    }
  });

  test('the cursor stays where it is unless text was dropped', () {
    const inside = TextEditingValue(
      text: '1660',
      selection: TextSelection.collapsed(offset: 2),
    );
    expect(formatter.formatEditUpdate(old, inside), inside);

    final dropped = formatter.formatEditUpdate(
      old,
      const TextEditingValue(
        text: '1660 kcal',
        selection: TextSelection.collapsed(offset: 9),
      ),
    );
    expect(dropped.selection, const TextSelection.collapsed(offset: 4));
  });
}
