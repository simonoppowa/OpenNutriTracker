import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_height_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_target_weight_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

// Pins how the ruler in the weight and height dialogs looks, moves and
// reports. Everything goes through the dialogs and framework widgets, so the
// tests do not depend on which widget draws the ruler.

/// Width of one tick along the ruler.
const _tick = 60.0;

/// The red marker in the middle is 3 px wide and takes touches, so drags start
/// beside it.
const _besideMarker = Offset(40, 0);

final _wheel = find.byType(ListWheelScrollView);

/// What the dialog closed with. `closed` tells "closed with null" (Cancel)
/// from "still open".
class _Outcome {
  Object? value;
  bool closed = false;
}

Future<_Outcome> _open(
  WidgetTester tester,
  Widget dialog, {
  Size size = const Size(400, 800),
  double textScale = 1,
  TextDirection direction = TextDirection.ltr,
  Brightness brightness = Brightness.light,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final outcome = _Outcome();
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(textDirection: direction, child: child!),
      ),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            outcome.value = await showDialog<Object?>(
              context: context,
              builder: (_) => dialog,
            );
            outcome.closed = true;
          },
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return outcome;
}

Future<void> _ok(WidgetTester tester) async {
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

/// Drags by [dx] and lets go without speed, so nothing flings. Nothing else in
/// the dialog competes for the drag, so the ruler follows from the first pixel.
Future<void> _slowDrag(WidgetTester tester, double dx) async {
  final gesture = await tester.startGesture(
    tester.getCenter(_wheel) + _besideMarker,
  );
  await gesture.moveBy(Offset(dx, 0));
  await tester.pump(const Duration(seconds: 1));
  await gesture.up();
  await tester.pumpAndSettle();
}

Future<void> _fling(WidgetTester tester, double dx) async {
  await tester.flingFrom(
    tester.getCenter(_wheel) + _besideMarker,
    Offset(dx, 0),
    3000,
  );
}

/// Flings until the ruler has reached its end in the direction of [dx].
Future<void> _flingToEnd(WidgetTester tester, double dx) async {
  for (var i = 0; i < 60; i++) {
    await _fling(tester, dx);
    await tester.pumpAndSettle();
  }
}

double _offset(WidgetTester tester) =>
    tester.widget<ListWheelScrollView>(_wheel).controller!.offset;

/// The ruler labels in view, from left to right. The labels are the texts that
/// carry their number in spans of their own; the tick marks are plain texts.
List<RichText> _labels(WidgetTester tester) => tester
    .widgetList<RichText>(
      find.descendant(of: _wheel, matching: find.byType(RichText)),
    )
    .where((text) => text.text.toPlainText() != '|')
    .toList();

RichText _label(WidgetTester tester, String text) =>
    _labels(tester).singleWhere((l) => l.text.toPlainText() == text);

/// The label under the marker.
String _centreLabel(WidgetTester tester) {
  final centre = tester.getCenter(_wheel).dx;
  double distance(RichText l) =>
      (tester.getCenter(find.byWidget(l)).dx - centre).abs();
  final labels = _labels(tester)
    ..sort((a, b) => distance(a).compareTo(distance(b)));
  return labels.first.text.toPlainText();
}

/// The style of each character of [label].
List<TextStyle> _styles(RichText label) => [
  for (final span in (label.text as TextSpan).children!.cast<TextSpan>())
    for (var i = 0; i < span.text!.length; i++) span.style!,
];

typedef _Ruler = ({
  String name,
  String identifier,
  Widget Function(double kg) dialog,
  double start,
  String startLabel,
  double step,
  double range,
  String unit,
  double Function(Object? result) read,
});

final _rulers = <_Ruler>[
  (
    name: 'weight in kg',
    identifier: 'set-weight-dialog-picker',
    dialog: (v) => SetWeightDialog(initialKg: v, unit: BodyWeightUnit.kg),
    start: 80,
    startLabel: '80kg',
    step: 0.1,
    range: 50,
    unit: 'kg',
    read: (r) => r! as double,
  ),
  (
    name: 'weight in lb',
    identifier: 'set-weight-dialog-picker',
    dialog: (v) => SetWeightDialog(
      initialKg: UnitCalc.lbsToKg(v),
      unit: BodyWeightUnit.lb,
    ),
    start: 180,
    startLabel: '180lbs',
    step: 0.2,
    range: 100,
    unit: 'lbs',
    read: (r) => UnitCalc.kgToLbs(r! as double),
  ),
  (
    name: 'target weight in kg',
    identifier: 'set-target-weight-dialog-picker',
    dialog: (v) => SetTargetWeightDialog(
      initialKg: v,
      hasExistingTarget: true,
      unit: BodyWeightUnit.kg,
    ),
    start: 80,
    startLabel: '80kg',
    step: 0.1,
    range: 50,
    unit: 'kg',
    read: (r) => (r! as TargetWeightDialogResult).value!,
  ),
  (
    name: 'target weight in lb',
    identifier: 'set-target-weight-dialog-picker',
    dialog: (v) => SetTargetWeightDialog(
      initialKg: UnitCalc.lbsToKg(v),
      hasExistingTarget: false,
      unit: BodyWeightUnit.lb,
    ),
    start: 180,
    startLabel: '180lbs',
    step: 0.2,
    range: 100,
    unit: 'lbs',
    read: (r) => UnitCalc.kgToLbs((r! as TargetWeightDialogResult).value!),
  ),
  (
    name: 'height in cm',
    identifier: 'set-height-dialog-picker',
    dialog: (v) => SetHeightDialog(userHeightCm: v, usesImperialUnits: false),
    start: 180,
    startLabel: '180cm',
    step: 0.5,
    range: 100,
    unit: 'cm',
    read: (r) => r! as double,
  ),
];

Widget _kgDialog(double kg) =>
    SetWeightDialog(initialKg: kg, unit: BodyWeightUnit.kg);

void main() {
  for (final ruler in _rulers) {
    group(ruler.name, () {
      testWidgets('starts on the current value and keeps it on OK', (
        tester,
      ) async {
        final outcome = await _open(tester, ruler.dialog(ruler.start));

        expect(_centreLabel(tester), ruler.startLabel);
        await _ok(tester);
        expect(ruler.read(outcome.value), closeTo(ruler.start, 1e-9));
      });

      testWidgets('moves one step per tick in both directions', (tester) async {
        final outcome = await _open(tester, ruler.dialog(ruler.start));

        await _slowDrag(tester, -5 * _tick);
        await _slowDrag(tester, 2 * _tick);
        await _ok(tester);

        expect(
          ruler.read(outcome.value),
          closeTo(ruler.start + 3 * ruler.step, 1e-9),
        );
      });

      testWidgets('stops at the upper limit', (tester) async {
        final outcome = await _open(tester, ruler.dialog(ruler.start));

        await _flingToEnd(tester, -300);
        final end = _offset(tester);
        await _fling(tester, -300);
        await tester.pumpAndSettle();

        expect(_offset(tester), end);
        await _ok(tester);
        expect(
          ruler.read(outcome.value),
          closeTo(ruler.start + ruler.range, 1e-9),
        );
      });

      testWidgets('stops at the lower limit', (tester) async {
        final outcome = await _open(tester, ruler.dialog(ruler.start));

        await _flingToEnd(tester, 300);

        expect(_offset(tester), 0);
        await _ok(tester);
        expect(
          ruler.read(outcome.value),
          closeTo(ruler.start - ruler.range, 1e-9),
        );
      });

      testWidgets('has an identifier on the ruler alone', (tester) async {
        final handle = tester.ensureSemantics();
        await _open(tester, ruler.dialog(ruler.start));

        final picker = find.bySemanticsIdentifier(ruler.identifier);
        expect(picker, findsOne);
        // The bounds a UI driver drags in: the ruler, not the whole dialog.
        expect(tester.getSemantics(picker).rect.height, 100);
        expect(
          find.descendant(of: picker, matching: _wheel, matchRoot: true),
          findsOne,
        );

        handle.dispose();
      });
    });
  }

  group('value', () {
    testWidgets('an untouched value is not rounded to the ruler', (
      tester,
    ) async {
      final outcome = await _open(tester, _kgDialog(82.34));

      expect(_centreLabel(tester), '82.3kg');
      await _ok(tester);
      expect(outcome.value, 82.34);
    });

    testWidgets('a selected value is rounded to one decimal', (tester) async {
      final outcome = await _open(tester, _kgDialog(82.34));

      await _slowDrag(tester, -_tick);
      await _ok(tester);

      expect(outcome.value, 82.4);
    });

    testWidgets('coming back to the first tick selects its rounded value', (
      tester,
    ) async {
      final outcome = await _open(tester, _kgDialog(82.34));

      await _slowDrag(tester, -_tick);
      await _slowDrag(tester, _tick);
      await _ok(tester);

      expect(outcome.value, 82.3);
    });

    testWidgets('Cancel drops the selection', (tester) async {
      final outcome = await _open(tester, _kgDialog(80));

      await _slowDrag(tester, -3 * _tick);
      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();

      expect(outcome.closed, isTrue);
      expect(outcome.value, isNull);
    });

    // Below the range the lower limit is cut off at 1, so the middle of the
    // ruler is no longer the current weight. Pinned as it is today.
    testWidgets('a low weight starts on the middle of the shortened ruler', (
      tester,
    ) async {
      final outcome = await _open(tester, _kgDialog(30));

      expect(_centreLabel(tester), '40.5kg');
      await _ok(tester);
      expect(outcome.value, 30);
    });

    testWidgets('a low weight cannot go below 1', (tester) async {
      final outcome = await _open(tester, _kgDialog(30));

      await _flingToEnd(tester, 300);
      await _ok(tester);

      expect(outcome.value, 1);
    });
  });

  group('movement', () {
    testWidgets('a slow drag stays where it is let go, without snapping', (
      tester,
    ) async {
      await _open(tester, _kgDialog(80));
      final start = _offset(tester);

      await _slowDrag(tester, -80);

      expect(_offset(tester), start + 80);
    });

    testWidgets('a value is selected once its tick is the nearest', (
      tester,
    ) async {
      final outcome = await _open(tester, _kgDialog(80));

      await _slowDrag(tester, -29);
      expect(_styles(_label(tester, '80kg')).first.color, Colors.grey);
      await _slowDrag(tester, -2);
      expect(_styles(_label(tester, '80.1kg')).first.color, Colors.blue);

      await _ok(tester);
      expect(outcome.value, 80.1);
    });

    testWidgets('a fling runs on after the finger is lifted', (tester) async {
      await _open(tester, _kgDialog(80));
      final start = _offset(tester);

      await _fling(tester, -100);
      final lifted = _offset(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final running = _offset(tester);
      await tester.pumpAndSettle();
      final settled = _offset(tester);

      expect(lifted, greaterThan(start));
      expect(running, greaterThan(lifted));
      expect(settled, greaterThan(running));
      // Friction decides where it ends, not the ticks.
      expect(settled % _tick, isNot(closeTo(0, 0.5)));
    });

    testWidgets('OK during a fling takes the value passing the marker', (
      tester,
    ) async {
      final outcome = await _open(tester, _kgDialog(80));

      await _fling(tester, -100);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final passing = _offset(tester);
      await tester.tap(find.text('OK'));
      await tester.pump();
      await tester.pumpAndSettle();

      final expected = 30 + (passing / _tick).round() * 0.1;
      expect(outcome.value, closeTo(expected, 1e-9));
    });

    testWidgets('follows quick changes of direction', (tester) async {
      final outcome = await _open(tester, _kgDialog(80));
      final start = _offset(tester);

      for (var i = 0; i < 5; i++) {
        await _fling(tester, -120);
        await tester.pump(const Duration(milliseconds: 16));
        await _fling(tester, 120);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      // Stop the ruler with a touch and go to a known tick.
      await _slowDrag(tester, _offset(tester) - (start + 4 * _tick));
      await _ok(tester);

      expect(outcome.value, closeTo(80.4, 1e-9));
    });

    // The dialogs hand the ruler new limits around each selected value. It
    // must keep the ones it opened with, or the values would run away under
    // the finger.
    testWidgets('keeps its limits while the selection moves', (tester) async {
      await _open(tester, _kgDialog(80));

      await _slowDrag(tester, -10 * _tick);
      expect(_centreLabel(tester), '81kg');
      await _slowDrag(tester, 10 * _tick);
      expect(_centreLabel(tester), '80kg');
    });

    testWidgets('gives no haptic feedback and plays no sound', (tester) async {
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          calls.add(call.method);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await _open(tester, _kgDialog(80));
      calls.clear();

      await _slowDrag(tester, -3 * _tick);
      await _fling(tester, -100);
      await tester.pumpAndSettle();

      expect(calls, isNot(contains('HapticFeedback.vibrate')));
      expect(calls, isNot(contains('SystemSound.play')));
    }, variant: TargetPlatformVariant.mobile());
  });

  group('look', () {
    testWidgets('all labels are grey until the ruler is moved', (tester) async {
      await _open(tester, _kgDialog(80));

      for (final label in _labels(tester)) {
        for (final style in _styles(label)) {
          expect(style.color, Colors.grey);
        }
      }
    });

    testWidgets('only the selected label is blue and larger', (tester) async {
      await _open(tester, _kgDialog(80));

      await _slowDrag(tester, -2 * _tick);

      final selected = _styles(_label(tester, '80.2kg'));
      expect(selected.map((s) => s.color).toSet(), {Colors.blue});
      expect(selected.map((s) => s.fontSize), [15, 15, 12, 12, 15, 15]);
      final other = _styles(_label(tester, '80.1kg'));
      expect(other.map((s) => s.color).toSet(), {Colors.grey});
      expect(other.map((s) => s.fontSize), [14, 14, 11, 11, 14, 14]);
    });

    testWidgets('whole numbers are bold and drop the decimal', (tester) async {
      await _open(tester, _kgDialog(80));

      expect(_styles(_label(tester, '80kg')).first.fontWeight, FontWeight.w800);
      expect(
        _styles(_label(tester, '79.9kg')).first.fontWeight,
        FontWeight.w400,
      );
    });

    for (final brightness in Brightness.values) {
      testWidgets('has a red marker in the middle (${brightness.name})', (
        tester,
      ) async {
        await _open(tester, _kgDialog(80), brightness: brightness);

        final marker = find.byWidgetPredicate((w) {
          final decoration = w is DecoratedBox ? w.decoration : null;
          return decoration is BoxDecoration &&
              decoration.borderRadius ==
                  const BorderRadius.all(Radius.circular(10)) &&
              decoration.color?.toARGB32() == 0x4DF44336;
        });
        expect(tester.getSize(marker), const Size(3, 74));
        expect(tester.getCenter(marker), tester.getCenter(_wheel));
        expect(tester.getRect(_wheel).height, closeTo(84, 0.001));
      });
    }

    testWidgets('the system text size does not scale the numbers', (
      tester,
    ) async {
      Future<Size> centreSize(double scale) async {
        await _open(tester, _kgDialog(80.3), textScale: scale);
        final size = tester
            .getRect(find.byWidget(_label(tester, '80.3kg')))
            .size;
        await tester.tap(find.text('CANCEL'));
        await tester.pumpAndSettle();
        return size;
      }

      final normal = await centreSize(1);
      final large = await centreSize(3);

      expect(large.width, closeTo(normal.width, 0.1));
      expect(large.height, closeTo(normal.height, 0.1));
    });

    for (final (size, textScale) in [
      (const Size(240, 480), 1.0),
      (const Size(320, 568), 2.0),
    ]) {
      testWidgets('fits and works at $size with text x$textScale', (
        tester,
      ) async {
        final outcome = await _open(
          tester,
          _kgDialog(80),
          size: size,
          textScale: textScale,
        );
        expect(_centreLabel(tester), '80kg');
        expect(tester.getRect(_wheel).height, closeTo(84, 0.001));

        await _slowDrag(tester, -2 * _tick);
        await _ok(tester);

        expect(outcome.value, 80.2);
      });
    }
  });

  group('right to left', () {
    testWidgets('higher values stay on the right and dragging left raises', (
      tester,
    ) async {
      final outcome = await _open(
        tester,
        _kgDialog(80),
        direction: TextDirection.rtl,
      );

      double x(String label) =>
          tester.getCenter(find.byWidget(_label(tester, label))).dx;
      expect(x('79.9kg'), lessThan(x('80kg')));
      expect(x('80kg'), lessThan(x('80.1kg')));

      await _slowDrag(tester, -3 * _tick);
      await _ok(tester);
      expect(outcome.value, closeTo(80.3, 1e-9));
    });
  });

  group('screen reader', () {
    testWidgets('reads the values in view and can scroll', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester, _kgDialog(80));

      final ruler = tester.getSemantics(
        find.descendant(of: _wheel, matching: find.byType(ListWheelViewport)),
      );
      final data = ruler.getSemanticsData();
      expect(data.hasAction(SemanticsAction.scrollUp), isTrue);
      expect(data.hasAction(SemanticsAction.scrollDown), isTrue);

      final labels = <String>[];
      ruler.visitChildren((node) {
        labels.add(node.label);
        return true;
      });
      expect(
        labels,
        containsAllInOrder(['|\n79.9kg\n|', '|\n80kg\n|', '|\n80.1kg\n|']),
      );

      handle.dispose();
    });
  });
}
