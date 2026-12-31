import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/styles/accent_colors.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/calc/bmi_calc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_overview.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/contrast.dart';

const _blue = (Color(0xFF2F6FB0), Color(0xFF7FB6F0));
const _green = (Color(0xFF0E7A4D), Color(0xFF34D08A));
const _amber = (Color(0xFFB87410), Color(0xFFF2B45A));
const _red = (Color(0xFFC4453A), Color(0xFFFFB4AB));

/// BMI value -> category, expected ring in light and dark, and the category
/// name, which the card leaves to the info button (#1753). Values sit on each
/// limit and just below.
const _cases = <(double, (Color, Color), String)>[
  (12.0, _blue, 'Underweight'),
  (18.49, _blue, 'Underweight'),
  (18.5, _green, 'Normal Weight'),
  (24.99, _green, 'Normal Weight'),
  (25.0, _amber, 'Pre-obesity'),
  (29.99, _amber, 'Pre-obesity'),
  (30.0, _red, 'Obesity Class I'),
  (34.99, _red, 'Obesity Class I'),
  (35.0, _red, 'Obesity Class II'),
  (39.99, _red, 'Obesity Class II'),
  (40.0, _red, 'Obesity Class III'),
  (60.0, _red, 'Obesity Class III'),
];

Future<void> _pump(WidgetTester tester, double bmi, AppPalette palette) async {
  await tester.pumpWidget(
    MaterialApp(
      // A new key per theme, so no AnimatedTheme blend is read as the result.
      key: UniqueKey(),
      theme: buildAppTheme(palette),
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(
        body: BMIOverview(
          bmiValue: bmi,
          nutritionalStatus: BMICalc.getNutritionalStatus(bmi),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

BoxDecoration _ring(WidgetTester tester) => tester
    .widgetList<Container>(
      find.descendant(
        of: find.byType(BMIOverview),
        matching: find.byType(Container),
      ),
    )
    .map((c) => c.decoration)
    .whereType<BoxDecoration>()
    .singleWhere((d) => d.shape == BoxShape.circle);

void main() {
  for (final base in [AppPalette.light, AppPalette.dark]) {
    final isDark = base.brightness == Brightness.dark;
    group('BMI ring, ${base.brightness.name}', () {
      for (final (bmi, colors, label) in _cases) {
        testWidgets('$bmi is $label in its own colour', (tester) async {
          await _pump(tester, bmi, base);

          final expected = isDark ? colors.$2 : colors.$1;
          final ring = _ring(tester);
          expect((ring.border! as Border).top.color, expected);
          expect(ring.color!.withValues(alpha: 1), expected);
          // Colour is never the only signal: the category is not on the card
          // (#1753), but behind a button that says so.
          expect(find.text(label), findsNothing);
          expect(
            find.byTooltip('BMI formula and WHO category'),
            findsOneWidget,
          );
        });
      }

      testWidgets('no accent changes any category', (tester) async {
        for (final bmi in [17.0, 22.0, 27.0, 32.0, 37.0, 42.0]) {
          await _pump(tester, bmi, base);
          final defaultRing = _ring(tester);
          for (final accent in accentPresetColors) {
            await _pump(tester, bmi, base.withAccent(accent));
            expect(_ring(tester), defaultRing, reason: '$bmi with $accent');
          }
        }
      });

      testWidgets('ring and text keep their contrast', (tester) async {
        for (final bmi in [17.0, 22.0, 27.0, 32.0, 37.0, 42.0]) {
          await _pump(tester, bmi, base);
          final ring = _ring(tester);
          expect(
            contrastRatio((ring.border! as Border).top.color, base.canvas),
            greaterThanOrEqualTo(3),
            reason: 'ring on canvas at $bmi',
          );
          final fill = Color.alphaBlend(ring.color!, base.canvas);
          for (final text in ['$bmi', 'BMI']) {
            expect(
              contrastRatio(
                tester.widget<Text>(find.text(text)).style!.color!,
                fill,
              ),
              greaterThanOrEqualTo(4.5),
              reason: '"$text" on the tinted fill at $bmi',
            );
          }
        }
      });
    });
  }
}
