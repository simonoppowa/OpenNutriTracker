import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_target_weight_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

// Everything goes through the dialogs and framework widgets, so these tests do
// not depend on which widget draws the ruler.

final _wheel = find.byType(ListWheelScrollView);

/// Width of one step along the ruler.
const _step = 60.0;

/// Opens [dialog] and returns a getter for what it popped.
Future<Object? Function()> _open(WidgetTester tester, Widget dialog) async {
  Object? popped;
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.supportedLocales,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => popped = await showDialog<Object?>(
            context: context,
            builder: (_) => dialog,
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

/// The ruler labels in view, from left to right.
List<String> _labels(WidgetTester tester) {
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
  return [for (final x in byPosition.keys.toList()..sort()) byPosition[x]!];
}

/// The label under the marker, with as many labels on its left as on its right.
String _centreLabel(WidgetTester tester) {
  final labels = _labels(tester);
  return labels[labels.length ~/ 2];
}

typedef _Dialog = ({
  String name,
  Widget Function(double kg, BodyWeightUnit unit) build,
  double Function(Object? popped) savedKg,
});

final _dialogs = <_Dialog>[
  (
    name: 'weight dialog',
    build: (kg, unit) => SetWeightDialog(initialKg: kg, unit: unit),
    savedKg: (popped) => popped! as double,
  ),
  (
    name: 'target weight dialog',
    build: (kg, unit) => SetTargetWeightDialog(
      initialKg: kg,
      hasExistingTarget: true,
      unit: unit,
    ),
    savedKg: (popped) => (popped! as TargetWeightDialogResult).value!,
  ),
];

void main() {
  for (final dialog in _dialogs) {
    group(dialog.name, () {
      for (final (kg, labels) in [
        (2.0, ['1.9kg', '2kg', '2.1kg']),
        (30.0, ['29.9kg', '30kg', '30.1kg']),
        (48.0, ['47.9kg', '48kg', '48.1kg']),
        (50.9, ['50.8kg', '50.9kg', '51kg']),
        (51.0, ['50.9kg', '51kg', '51.1kg']),
        (75.0, ['74.9kg', '75kg', '75.1kg']),
        (640.0, ['639.9kg', '640kg', '640.1kg']),
      ]) {
        testWidgets('opens on $kg kg', (tester) async {
          final popped = await _open(
            tester,
            dialog.build(kg, BodyWeightUnit.kg),
          );

          expect(_centreLabel(tester), labels[1]);
          expect(_labels(tester), containsAllInOrder(labels));
          await _ok(tester);
          expect(dialog.savedKg(popped()), kg);
        });
      }

      for (final (lb, labels) in [
        (66.0, ['65.8lbs', '66lbs', '66.2lbs']),
        (100.0, ['99.8lbs', '100lbs', '100.2lbs']),
        (160.0, ['159.8lbs', '160lbs', '160.2lbs']),
      ]) {
        testWidgets('opens on $lb lb', (tester) async {
          final popped = await _open(
            tester,
            dialog.build(UnitCalc.lbsToKg(lb), BodyWeightUnit.lb),
          );

          expect(_centreLabel(tester), labels[1]);
          expect(_labels(tester), containsAllInOrder(labels));
          await _ok(tester);
          expect(UnitCalc.kgToLbs(dialog.savedKg(popped())), lb);
        });
      }

      testWidgets('the first step from a low weight does not jump', (
        tester,
      ) async {
        final popped = await _open(tester, dialog.build(48, BodyWeightUnit.kg));

        await _drag(tester, 1);
        await _ok(tester);

        expect(dialog.savedKg(popped()), 48.1);
      });

      testWidgets('keeps its range while a low weight is moved', (
        tester,
      ) async {
        final popped = await _open(tester, dialog.build(30, BodyWeightUnit.kg));

        await _drag(tester, -10);
        expect(_centreLabel(tester), '29kg');
        await _drag(tester, 10);
        expect(_centreLabel(tester), '30kg');
        await _drag(tester, 10);
        expect(_centreLabel(tester), '31kg');
        await _ok(tester);

        expect(dialog.savedKg(popped()), 31);
      });

      testWidgets('ends at 1 kg and can be opened there again', (tester) async {
        final popped = await _open(tester, dialog.build(2, BodyWeightUnit.kg));

        await _drag(tester, -20);
        expect(tester.takeException(), isNull);
        await _ok(tester);
        expect(dialog.savedKg(popped()), 1);

        await _open(tester, dialog.build(1, BodyWeightUnit.kg));
        expect(tester.takeException(), isNull);
        expect(_wheel, findsOne);
      });

      for (final unit in [BodyWeightUnit.kg, BodyWeightUnit.lb]) {
        for (final kg in [-200.0, 0.0]) {
          testWidgets('an invalid $kg kg opens a usable ruler in $unit', (
            tester,
          ) async {
            final popped = await _open(tester, dialog.build(kg, unit));

            expect(tester.takeException(), isNull);
            await _drag(tester, 1);
            await _ok(tester);
            expect(dialog.savedKg(popped()), greaterThan(1));
          });
        }
      }
    });
  }
}
