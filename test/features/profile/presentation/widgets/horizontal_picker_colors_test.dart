import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/horizontal_picker.dart';

import '../../../../helpers/contrast.dart';

// The colours of the ruler on a dialog, and that the fixed marker stays clear
// of the value under it.

const _markers = ['ruler-marker-top', 'ruler-marker-bottom'];

Future<void> _pumpRuler(
  WidgetTester tester,
  AppPalette palette, {
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(palette),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Dialog(
          child: SizedBox(
            width: 400,
            child: HorizontalPicker(
              label: 'Weight',
              value: 70,
              height: 100,
              minValue: 60,
              maxValue: 80,
              divisions: 20,
              suffix: 'kg',
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _value(String value) => find.byWidgetPredicate(
  (widget) => widget is RichText && widget.text.toPlainText() == '${value}kg',
);

Finder _ticks(String value) => find.descendant(
  of: find.ancestor(of: _value(value), matching: find.byType(Column)).first,
  matching: find.byWidgetPredicate(
    (widget) => widget is RichText && widget.text.toPlainText() == '|',
  ),
);

/// Every colour the texts in [finder] are painted in, as seen on the dialog.
Set<Color> _painted(WidgetTester tester, Finder finder) {
  final dialog = tester.widget<Material>(
    find.ancestor(of: finder.first, matching: find.byType(Material)).first,
  );
  final colors = <Color>{};
  for (final element in finder.evaluate()) {
    var opacity = 1.0;
    element.visitAncestorElements((ancestor) {
      if (ancestor.widget case final Opacity widget) opacity *= widget.opacity;
      return true;
    });
    void visit(InlineSpan span, Color? inherited) {
      final text = span as TextSpan;
      final color = text.style?.color ?? inherited;
      if (text.text != null) {
        colors.add(
          Color.alphaBlend(
            color!.withValues(alpha: color.a * opacity),
            dialog.color!,
          ),
        );
      }
      for (final child in text.children ?? const <InlineSpan>[]) {
        visit(child, color);
      }
    }

    visit((element.widget as RichText).text, null);
  }
  return colors;
}

Future<void> _drag(WidgetTester tester, double dx) async {
  await tester.drag(find.byType(HorizontalPicker), Offset(dx, 0));
  await tester.pumpAndSettle();
}

void _expectMarkersClearOf(WidgetTester tester, String value) {
  // At the top and bottom of the ruler, inside its padding of 8.
  final ruler = tester.getRect(find.byType(HorizontalPicker)).deflate(8);
  final [top, bottom] = [
    for (final key in _markers) tester.getRect(find.byKey(ValueKey(key))),
  ];
  expect(top.top, moreOrLessEquals(ruler.top, epsilon: 0.01));
  expect(bottom.bottom, moreOrLessEquals(ruler.bottom, epsilon: 0.01));

  for (final key in _markers) {
    final marker = tester.getRect(find.byKey(ValueKey(key)));
    expect(marker.size, const Size(3, 12), reason: key);
    expect(
      marker.center.dx,
      moreOrLessEquals(tester.getCenter(_value(value)).dx, epsilon: 0.01),
      reason: key,
    );
    expect(
      marker.overlaps(tester.getRect(_value(value))),
      isFalse,
      reason: '$key crosses $value',
    );
  }
}

void main() {
  // The ticks take the app's font, and their height moves the value. The
  // labels keep the test font, whose wide squares size them no larger than the
  // platform font does in the app.
  setUpAll(() async {
    final font = File('fonts/Nunito.ttf').readAsBytes();
    await (FontLoader(
      'Nunito',
    )..addFont(font.then(ByteData.sublistView))).load();
  });

  for (final (name, palette) in [
    ('light', AppPalette.light),
    ('dark', AppPalette.dark),
  ]) {
    group(name, () {
      testWidgets('the values read on the dialog', (tester) async {
        await _pumpRuler(tester, palette);

        for (final color in _painted(tester, _value('69'))) {
          expect(
            contrastRatio(color, palette.surface),
            greaterThanOrEqualTo(4.5),
          );
        }
        expect(_painted(tester, _value('69')), {palette.textMuted});
        expect(_painted(tester, _ticks('69')), {palette.textMuted});

        await _drag(tester, -60);
        expect(_painted(tester, _value('71')), {palette.textStrong});
        expect(_painted(tester, _ticks('71')), {palette.textStrong});
        expect(_painted(tester, _value('70')), {palette.textMuted});
        expect(
          contrastRatio(palette.textStrong, palette.surface),
          greaterThanOrEqualTo(4.5),
        );
      });

      testWidgets('the marker is drawn in the text colour', (tester) async {
        await _pumpRuler(tester, palette);

        for (final key in _markers) {
          final box = tester.widget<Container>(
            find.descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(Container),
            ),
          );
          expect((box.decoration! as BoxDecoration).color, palette.textStrong);
        }
      });

      for (final textScale in [1.0, 2.0]) {
        testWidgets('the marker does not cross the value at '
            '${textScale}x text', (tester) async {
          await _pumpRuler(tester, palette, textScale: textScale);
          _expectMarkersClearOf(tester, '70');

          await _drag(tester, -2000);
          expect(_painted(tester, _value('80')), {palette.textStrong});
          _expectMarkersClearOf(tester, '80');

          await _drag(tester, 4000);
          expect(_painted(tester, _value('60')), {palette.textStrong});
          _expectMarkersClearOf(tester, '60');

          expect(tester.takeException(), isNull);
        });
      }
    });
  }
}
