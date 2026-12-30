import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_height_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_target_weight_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

// What a screen reader gets from the rulers in the weight, target weight and
// height dialogs, and that OK saves the value it was told.

final _wheel = find.byType(ListWheelScrollView);

/// Width of one step along the ruler.
const _step = 60.0;

typedef _Ruler = ({
  String name,
  String label,
  String identifier,
  Widget Function(double value) dialog,
  String unit,
  double start,
  double step,
  double range,

  /// The saved value in the unit of the ruler.
  double Function(Object? popped) saved,
});

final _rulers = <_Ruler>[
  for (final (unit, unitLabel, start, step, range) in [
    (BodyWeightUnit.kg, 'kg', 80.0, 0.1, 50.0),
    (BodyWeightUnit.lb, 'lbs', 180.0, 0.2, 100.0),
  ]) ...[
    (
      name: 'weight in $unitLabel',
      label: 'Weight',
      identifier: 'set-weight-dialog-picker',
      dialog: (v) => SetWeightDialog(initialKg: _toKg(v, unit), unit: unit),
      unit: unitLabel,
      start: start,
      step: step,
      range: range,
      saved: (popped) => _fromKg(popped! as double, unit),
    ),
    (
      name: 'target weight in $unitLabel',
      label: 'Target weight',
      identifier: 'set-target-weight-dialog-picker',
      dialog: (v) => SetTargetWeightDialog(
        initialKg: _toKg(v, unit),
        hasExistingTarget: true,
        unit: unit,
      ),
      unit: unitLabel,
      start: start,
      step: step,
      range: range,
      saved: (popped) =>
          _fromKg((popped! as TargetWeightDialogResult).value!, unit),
    ),
  ],
  (
    name: 'height in cm',
    label: 'Height',
    identifier: 'set-height-dialog-picker',
    dialog: (v) => SetHeightDialog(userHeightCm: v, usesImperialUnits: false),
    unit: 'cm',
    start: 180,
    step: 0.5,
    range: 100,
    saved: (popped) => popped! as double,
  ),
];

double _toKg(double value, BodyWeightUnit unit) =>
    unit == BodyWeightUnit.lb ? UnitCalc.lbsToKg(value) : value;

double _fromKg(double kg, BodyWeightUnit unit) =>
    unit == BodyWeightUnit.lb ? UnitCalc.kgToLbs(kg) : kg;

/// Opens [dialog] and returns a getter for what it popped.
Future<Object? Function()> _open(
  WidgetTester tester,
  Widget dialog, {
  Locale locale = const Locale('en'),
}) async {
  Object? popped;
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: S.localizationsDelegates,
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

Future<void> _ok(WidgetTester tester) async {
  await tester.tap(find.text(l10nEn.dialogOKLabel));
  await tester.pumpAndSettle();
}

/// Moves the wheel straight to one of its ends, as a long fling would.
Future<void> _toEnd(WidgetTester tester, {required bool upper}) async {
  final position = tester
      .widget<ListWheelScrollView>(_wheel)
      .controller!
      .position;
  position.jumpTo(upper ? position.maxScrollExtent : position.minScrollExtent);
  await tester.pumpAndSettle();
}

SemanticsData _data(WidgetTester tester, String identifier) => tester
    .getSemantics(find.bySemanticsIdentifier(identifier))
    .getSemanticsData();

Future<void> _perform(
  WidgetTester tester,
  String identifier,
  SemanticsAction action,
) async {
  tester.semantics.performAction(
    find.semantics.byPredicate((node) => node.identifier == identifier),
    action,
  );
  await tester.pumpAndSettle();
}

/// The number in an announcement such as "80.1 kg".
double _number(String announced, String unit) {
  expect(announced, endsWith(' $unit'));
  return double.parse(announced.substring(0, announced.length - unit.length));
}

void main() {
  for (final ruler in _rulers) {
    group(ruler.name, () {
      Future<void> increase(WidgetTester tester) =>
          _perform(tester, ruler.identifier, SemanticsAction.increase);
      Future<void> decrease(WidgetTester tester) =>
          _perform(tester, ruler.identifier, SemanticsAction.decrease);
      String text(double value) =>
          '${value.toStringAsFixed(1).replaceFirst('.0', '')} ${ruler.unit}';

      testWidgets('is one adjustable element with name, value and unit', (
        tester,
      ) async {
        await _open(tester, ruler.dialog(ruler.start));

        final node = tester.getSemantics(
          find.bySemanticsIdentifier(ruler.identifier),
        );
        final data = node.getSemanticsData();
        expect(data.label, ruler.label);
        expect(data.value, text(ruler.start));
        expect(data.increasedValue, text(ruler.start + ruler.step));
        expect(data.decreasedValue, text(ruler.start - ruler.step));
        expect(data.flagsCollection.isSlider, isTrue);
        expect(data.hasAction(SemanticsAction.increase), isTrue);
        expect(data.hasAction(SemanticsAction.decrease), isTrue);
        expect(data.hasAction(SemanticsAction.scrollUp), isFalse);
        expect(data.hasAction(SemanticsAction.scrollDown), isFalse);
        // The numbers on the ruler are not elements of their own.
        expect(node.childrenCount, 0);
        expect(find.semantics.byLabel(RegExp(r'\d')), findsNothing);
      });

      testWidgets('OK saves the announced value without a change', (
        tester,
      ) async {
        final popped = await _open(tester, ruler.dialog(ruler.start));

        final announced = _data(tester, ruler.identifier).value;
        await _ok(tester);

        expect(
          ruler.saved(popped()),
          closeTo(_number(announced, ruler.unit), 1e-9),
        );
      });

      testWidgets('increase and decrease go one step each', (tester) async {
        final popped = await _open(tester, ruler.dialog(ruler.start));

        for (final (move, steps) in [
          (increase, 1),
          (increase, 2),
          (increase, 3),
          (decrease, 2),
          (decrease, 1),
          (decrease, 0),
          (decrease, -1),
        ]) {
          final before = _data(tester, ruler.identifier);
          final promised = move == increase
              ? before.increasedValue
              : before.decreasedValue;
          await move(tester);
          final after = _data(tester, ruler.identifier).value;
          expect(after, promised);
          expect(after, text(ruler.start + steps * ruler.step));
        }
        await _ok(tester);

        expect(ruler.saved(popped()), closeTo(ruler.start - ruler.step, 1e-9));
      });

      testWidgets('dragging by touch still works and is announced', (
        tester,
      ) async {
        final popped = await _open(tester, ruler.dialog(ruler.start));

        // Not a whole number of steps: the ruler rests between two of them.
        await tester.timedDragFrom(
          tester.getCenter(_wheel) + const Offset(40, 0),
          const Offset(-3.3 * _step, 0),
          const Duration(seconds: 3),
        );
        await tester.pumpAndSettle();
        final dragged = _data(tester, ruler.identifier).value;
        expect(_number(dragged, ruler.unit), greaterThan(ruler.start));

        await increase(tester);
        final announced = _data(tester, ruler.identifier).value;
        expect(
          _number(announced, ruler.unit),
          closeTo(_number(dragged, ruler.unit) + ruler.step, 1e-9),
        );
        await _ok(tester);

        expect(
          ruler.saved(popped()),
          closeTo(_number(announced, ruler.unit), 1e-9),
        );
      });

      for (final upper in [true, false]) {
        testWidgets('stops at the ${upper ? 'upper' : 'lower'} end', (
          tester,
        ) async {
          final popped = await _open(tester, ruler.dialog(ruler.start));
          final sign = upper ? 1 : -1;
          final end = text(ruler.start + sign * ruler.range);
          final outwards = upper
              ? SemanticsAction.increase
              : SemanticsAction.decrease;

          await _toEnd(tester, upper: upper);
          var data = _data(tester, ruler.identifier);
          expect(data.value, end);
          expect(data.hasAction(outwards), isFalse);
          expect(upper ? data.increasedValue : data.decreasedValue, isEmpty);

          // One step back in, and out to the end again.
          await (upper ? decrease : increase)(tester);
          data = _data(tester, ruler.identifier);
          expect(
            data.value,
            text(ruler.start + sign * (ruler.range - ruler.step)),
          );
          expect(upper ? data.increasedValue : data.decreasedValue, end);
          await (upper ? increase : decrease)(tester);
          expect(_data(tester, ruler.identifier).value, end);
          await _ok(tester);

          expect(
            ruler.saved(popped()),
            closeTo(ruler.start + sign * ruler.range, 1e-9),
          );
        });
      }
    });
  }

  testWidgets('an increase stops a fling and is what OK saves', (tester) async {
    final popped = await _open(
      tester,
      const SetWeightDialog(initialKg: 80, unit: BodyWeightUnit.kg),
    );
    await tester.flingFrom(
      tester.getCenter(_wheel) + const Offset(40, 0),
      const Offset(-100, 0),
      3000,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final promised = _data(tester, 'set-weight-dialog-picker').increasedValue;
    await _perform(
      tester,
      'set-weight-dialog-picker',
      SemanticsAction.increase,
    );
    expect(_data(tester, 'set-weight-dialog-picker').value, promised);
    await _ok(tester);

    expect(popped(), _number(promised, 'kg'));
  });

  testWidgets('a stored weight with more decimals is announced with one', (
    tester,
  ) async {
    final popped = await _open(
      tester,
      const SetWeightDialog(initialKg: 82.34, unit: BodyWeightUnit.kg),
    );
    expect(_data(tester, 'set-weight-dialog-picker').value, '82.3 kg');
    await _ok(tester);
    expect(popped(), 82.34);
  });

  // The ruler opens on the middle of its range, which is not the current
  // height where the lower side is cut off.
  testWidgets('a low height is announced as what OK saves', (tester) async {
    final popped = await _open(
      tester,
      const SetHeightDialog(userHeightCm: 95, usesImperialUnits: false),
    );
    expect(_data(tester, 'set-height-dialog-picker').value, '95 cm');
    await _ok(tester);
    expect(popped(), 95);
  });

  // Below 101 cm the ruler opens above the height. At 100.6 cm the next step up
  // is the one it opens on.
  for (final height in [3.0, 60.0, 95.0, 100.6]) {
    for (final up in [true, false]) {
      testWidgets('${up ? 'increase' : 'decrease'} from $height cm goes one '
          'step from there', (tester) async {
        final popped = await _open(
          tester,
          SetHeightDialog(userHeightCm: height, usesImperialUnits: false),
        );
        final before = _data(tester, 'set-height-dialog-picker');
        final promised = _number(
          up ? before.increasedValue : before.decreasedValue,
          'cm',
        );
        expect(promised, up ? greaterThan(height) : lessThan(height));
        expect(promised, closeTo(height, 0.6));

        await _perform(
          tester,
          'set-height-dialog-picker',
          up ? SemanticsAction.increase : SemanticsAction.decrease,
        );
        expect(
          _number(_data(tester, 'set-height-dialog-picker').value, 'cm'),
          promised,
        );
        await _ok(tester);
        expect(popped(), promised);
      });
    }
  }

  testWidgets('a low weight ends at 1 kg', (tester) async {
    final popped = await _open(
      tester,
      const SetWeightDialog(initialKg: 2, unit: BodyWeightUnit.kg),
    );
    await _toEnd(tester, upper: false);
    final data = _data(tester, 'set-weight-dialog-picker');
    expect(data.value, '1 kg');
    expect(data.hasAction(SemanticsAction.decrease), isFalse);
    await _ok(tester);
    expect(popped(), 1);
  });

  testWidgets('name and number follow the app language', (tester) async {
    await _open(
      tester,
      const SetWeightDialog(initialKg: 80.5, unit: BodyWeightUnit.kg),
      locale: const Locale('de'),
    );
    final data = _data(tester, 'set-weight-dialog-picker');
    expect(data.label, 'Gewicht');
    expect(data.value, '80,5 kg');
    expect(data.increasedValue, '80,6 kg');
  });

  testWidgets('the date button below the ruler stays its own element', (
    tester,
  ) async {
    await _open(
      tester,
      const SetWeightDialog(
        initialKg: 80,
        unit: BodyWeightUnit.kg,
        allowDateSelection: true,
      ),
    );
    final ruler = tester.getSemantics(
      find.bySemanticsIdentifier('set-weight-dialog-picker'),
    );
    expect(ruler.label, 'Weight');
    expect(ruler.rect.height, 100);
    final date = tester
        .getSemantics(find.byType(OutlinedButton))
        .getSemanticsData();
    expect(date.label, isNotEmpty);
    expect(date.value, isEmpty);
    expect(date.hasAction(SemanticsAction.tap), isTrue);
  });

  // Stones and feet/inches have text fields in place of the ruler.
  for (final (name, prefix, dialog, fields, saved) in [
    (
      'weight in stones',
      'set-weight-dialog',
      const SetWeightDialog(initialKg: 80, unit: BodyWeightUnit.st) as Widget,
      {'stones': '13', 'pounds': '4'},
      UnitCalc.stLbToKg(13, 4),
    ),
    (
      'target weight in stones',
      'set-target-weight-dialog',
      const SetTargetWeightDialog(
        initialKg: 80,
        hasExistingTarget: true,
        unit: BodyWeightUnit.st,
      ),
      {'stones': '13', 'pounds': '4'},
      UnitCalc.stLbToKg(13, 4),
    ),
    (
      'height in feet and inches',
      'set-height-dialog',
      const SetHeightDialog(userHeightCm: 180, usesImperialUnits: true),
      {'feet': '6', 'inches': '0'},
      183.0,
    ),
  ]) {
    testWidgets('$name: OK saves what the text fields say', (tester) async {
      final popped = await _open(tester, dialog);
      expect(_wheel, findsNothing);

      for (final MapEntry(key: field, value: typed) in fields.entries) {
        final identifier = '$prefix-$field-input';
        await tester.enterText(
          find.descendant(
            of: find.bySemanticsIdentifier(identifier),
            matching: find.byType(TextField),
          ),
          typed,
        );
        await tester.pump();
        expect(_data(tester, identifier).label, isNotEmpty);
        expect(_data(tester, identifier).value, typed);
      }
      await _ok(tester);

      final result = popped();
      expect(
        result is TargetWeightDialogResult ? result.value : result,
        closeTo(saved, 1e-9),
      );
    });
  }
}
