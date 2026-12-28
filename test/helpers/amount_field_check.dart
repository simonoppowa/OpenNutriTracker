import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Types into the number field [field] the way a phone keyboard does, one
/// edit at a time, and checks that a key it cannot take is ignored while the
/// text before it stays.
///
/// [comma] is what the field shows for a typed comma.
Future<void> checkAmountField(
  WidgetTester tester,
  Finder field, {
  int maxDecimals = 2,
  String comma = ',',
}) async {
  await tester.ensureVisible(field);
  await tester.showKeyboard(field);
  await tester.pump();
  final controller = tester
      .widget<EditableText>(
        find.descendant(
          of: field,
          matching: find.byType(EditableText),
          matchRoot: true,
        ),
      )
      .controller;

  /// Replaces the characters from [start] to [end] with [typed], reported as
  /// the keyboard does: the whole new text and the new cursor.
  Future<void> edit(int start, int end, String typed) async {
    controller.selection = TextSelection(baseOffset: start, extentOffset: end);
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: controller.text.replaceRange(start, end, typed),
        selection: TextSelection.collapsed(offset: start + typed.length),
      ),
    );
    await tester.pump();
  }

  /// Types [keys] one by one behind the text.
  Future<void> type(String keys) async {
    for (final key in keys.split('')) {
      await edit(controller.text.length, controller.text.length, key);
    }
  }

  /// Replaces the whole text with [pasted].
  Future<void> paste(String pasted) => edit(0, controller.text.length, pasted);

  void expectField(String text, {int? cursor, String? reason}) {
    expect(controller.text, text, reason: reason);
    expect(
      controller.selection,
      TextSelection.collapsed(offset: cursor ?? text.length),
      reason: reason,
    );
  }

  final decimals = '345'.substring(0, maxDecimals);

  for (final (separator, shown) in [('.', '.'), (',', comma)]) {
    await paste('');
    await type('12$separator$decimals');
    final full = '12$shown$decimals';
    expectField(full);
    for (final key in ['9', '.', ',', '-', ' ']) {
      await type(key);
      expectField(full, reason: 'the key "$key" behind $full');
    }

    // In the middle: a digit goes in, a second separator does not.
    await edit(1, 1, '9');
    expectField('192$shown$decimals', cursor: 2);
    await edit(1, 1, '.');
    expectField('192$shown$decimals', cursor: 1);
    await edit(1, 1, ',');
    expectField('192$shown$decimals', cursor: 1);
    // A further decimal between the others.
    await edit(4, 4, '9');
    expectField('192$shown$decimals', cursor: 4);
    await edit(1, 2, '');
    expectField(full, cursor: 1);
  }

  // The selected text stays when what is pasted over it is no number.
  await paste('12');
  for (final invalid in ['1,000.5', '20-30', 'abc', '1 000', '.', ',']) {
    await paste(invalid);
    expect(controller.text, '12', reason: '"$invalid" pasted over 12');
  }
  await paste(' 45\n');
  expectField('45');

  // A number cannot start with a separator, and none stays there alone.
  await paste('');
  await type('.');
  expect(controller.text, '');
  await type('1.');
  await edit(0, 1, '');
  expect(controller.text, '');

  // A value filled in with more decimals than can be typed.
  controller.text = '13.333333333333334';
  await tester.pump();
  await edit(17, 18, '');
  expectField('13.33333333333333');
  await type('5');
  expectField('13.33333333333333');
  await edit(0, 1, '');
  expectField('3.33333333333333', cursor: 0);
  await edit(0, 0, '2');
  expectField('23.33333333333333', cursor: 1);
  while (controller.text.isNotEmpty) {
    final before = controller.text;
    await edit(before.length - 1, before.length, '');
    expectField(before.substring(0, before.length - 1));
  }

  // Leaves a plain number behind.
  await type('12');
  expectField('12');
}
