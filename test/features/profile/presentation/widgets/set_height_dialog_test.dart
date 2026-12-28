import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_height_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

final _dialog = find.byType(SetHeightDialog);
final _error = find.text(l10nEn.onboardingWrongHeightLabel);

Finder _field(String name) => find.descendant(
  of: find.bySemanticsIdentifier('set-height-dialog-$name-input'),
  matching: find.byType(TextField),
);

/// Opens the dialog in feet and inches on 5 ft 9 in and returns a getter for
/// the height it closed with.
Future<double? Function()> _open(WidgetTester tester) async {
  double? popped;
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.supportedLocales,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => popped = await showDialog<double>(
            context: context,
            builder: (_) => const SetHeightDialog(
              userHeightCm: 175.26,
              usesImperialUnits: true,
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => popped;
}

Future<void> _enter(WidgetTester tester, String feet, String inches) async {
  await tester.enterText(_field('feet'), feet);
  await tester.enterText(_field('inches'), inches);
  await tester.pumpAndSettle();
}

Future<void> _tapOk(WidgetTester tester) async {
  await tester.tap(find.text(l10nEn.dialogOKLabel));
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, feet, inches) in [
    ('empty', '', ''),
    ('without inches', '5', ''),
    ('zero', '0', '0'),
    ('too low', '0', '11'),
    ('too high', '9', '11'),
  ]) {
    testWidgets('feet and inches $name: says so and saves once corrected', (
      tester,
    ) async {
      final popped = await _open(tester);
      expect(_error, findsNothing);

      await _enter(tester, feet, inches);
      await _tapOk(tester);

      expect(_dialog, findsOneWidget);
      expect(_error, findsOneWidget);
      expect(tester.widget<TextField>(_field('feet')).controller!.text, feet);
      expect(
        tester.widget<TextField>(_field('inches')).controller!.text,
        inches,
      );

      await _enter(tester, '6', '0');
      expect(_error, findsNothing);
      await _tapOk(tester);

      expect(_dialog, findsNothing);
      expect(popped(), 183);
    });
  }

  testWidgets('the error can be reached above the keyboard on a small phone', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1
      ..viewInsets = const FakeViewPadding(bottom: 253);
    addTearDown(tester.view.reset);
    await _open(tester);
    await _enter(tester, '', '');

    await tester.ensureVisible(_error);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(_error.hitTestable(), findsOneWidget);
  });

  testWidgets('an invalid height can be cancelled', (tester) async {
    final popped = await _open(tester);
    await _enter(tester, '', '');

    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();

    expect(_dialog, findsNothing);
    expect(popped(), isNull);
  });
}
