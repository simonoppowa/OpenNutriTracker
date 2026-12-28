import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_height_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

// Everything goes through the dialog and framework widgets, so these tests do
// not depend on which widget draws the ruler.

final _wheel = find.byType(ListWheelScrollView);

/// Width of one step along the ruler.
const _step = 60.0;

/// Opens the dialog and returns a getter for the height it popped.
Future<double? Function()> _open(
  WidgetTester tester,
  double cm, {
  bool usesImperialUnits = false,
}) async {
  double? popped;
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.supportedLocales,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => popped = await showDialog<double>(
            context: context,
            builder: (_) => SetHeightDialog(
              userHeightCm: cm,
              usesImperialUnits: usesImperialUnits,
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

/// Drags the ruler by [steps] towards higher (positive) or lower values and
/// lets go without speed. The red marker in the middle takes touches, so the
/// drag starts beside it.
Future<void> _drag(WidgetTester tester, int steps) async {
  final gesture = await tester.startGesture(
    tester.getCenter(_wheel) + const Offset(40, 0),
  );
  await gesture.moveBy(Offset(-steps * _step, 0));
  await tester.pump(const Duration(seconds: 1));
  await gesture.up();
  await tester.pumpAndSettle();
}

Future<void> _ok(WidgetTester tester) async {
  await tester.tap(find.text(l10nEn.dialogOKLabel));
  await tester.pumpAndSettle();
}

/// The label under the marker and the ones next to it, from left to right.
List<String> _middleLabels(WidgetTester tester) {
  final labels = find.descendant(
    of: _wheel,
    matching: find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText() != '|',
    ),
  );
  final byPosition = {
    for (final element in labels.evaluate())
      tester.getCenter(find.byWidget(element.widget)).dx:
          (element.widget as RichText).text.toPlainText(),
  };
  final positions = byPosition.keys.toList()..sort();
  final middle = positions.length ~/ 2;
  return [
    for (final x in positions.sublist(middle - 1, middle + 2)) byPosition[x]!,
  ];
}

void main() {
  group('height ruler', () {
    for (final (cm, labels) in [
      (2.0, ['1.5cm', '2cm', '2.5cm']),
      (Ranges.minHeight, ['29.5cm', '30cm', '30.5cm']),
      (95.0, ['94.5cm', '95cm', '95.5cm']),
      (95.3, ['94.8cm', '95.3cm', '95.8cm']),
      (99.06, ['98.6cm', '99.1cm', '99.6cm']), // 3 ft 3 in
      (100.0, ['99.5cm', '100cm', '100.5cm']),
      (100.9, ['100.4cm', '100.9cm', '101.4cm']),
      (101.0, ['100.5cm', '101cm', '101.5cm']),
      (101.2, ['100.7cm', '101.2cm', '101.7cm']),
      (170.18, ['169.7cm', '170.2cm', '170.7cm']), // 5 ft 7 in
      (Ranges.maxHeight, ['299.5cm', '300cm', '300.5cm']),
    ]) {
      testWidgets('opens on $cm cm and OK keeps it', (tester) async {
        final popped = await _open(tester, cm);

        expect(_middleLabels(tester), labels);
        await _ok(tester);
        expect(popped(), cm);
      });
    }

    testWidgets('the first step from a low height does not jump', (
      tester,
    ) async {
      final popped = await _open(tester, 95);

      await _drag(tester, 1);
      await _ok(tester);

      expect(popped(), 95.5);
    });

    testWidgets('keeps its range while a low height is moved', (tester) async {
      final popped = await _open(tester, 95);

      await _drag(tester, -10);
      expect(_middleLabels(tester)[1], '90cm');
      await _drag(tester, 20);
      expect(_middleLabels(tester)[1], '100cm');
      await _ok(tester);

      expect(popped(), 100);
    });

    testWidgets('ends at 1 cm and can be opened there again', (tester) async {
      final popped = await _open(tester, 2);

      await _drag(tester, -20);
      expect(tester.takeException(), isNull);
      await _ok(tester);
      expect(popped(), 1);

      final poppedAgain = await _open(tester, 1);
      expect(tester.takeException(), isNull);
      await _ok(tester);
      expect(poppedAgain(), 1);
    });

    for (final cm in [-200.0, 0.0]) {
      testWidgets('an invalid $cm cm opens a usable ruler', (tester) async {
        final popped = await _open(tester, cm);

        expect(tester.takeException(), isNull);
        await _drag(tester, 1);
        await _ok(tester);
        expect(popped(), greaterThan(1));
      });
    }
  });

  for (final cm in [
    Ranges.minHeight,
    95.3,
    100.9,
    101.0,
    101.2,
    170.18,
    172.4,
    Ranges.maxHeight,
  ]) {
    testWidgets('feet and inches: OK keeps $cm cm', (tester) async {
      final popped = await _open(tester, cm, usesImperialUnits: true);

      expect(_wheel, findsNothing);
      await _ok(tester);
      expect(popped(), cm);
    });
  }
}
