import 'package:animated_flip_counter/animated_flip_counter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/home/presentation/widgets/dashboard_widget.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

void main() {
  group('gauge text on a 320 dp phone', () {
    setUpAll(() async {
      // The test font draws every glyph as a square, far wider than the
      // app's own digits.
      await (FontLoader(
        'Nunito',
      )..addFont(rootBundle.load('fonts/Nunito.ttf'))).load();
    });

    Rect onScreen(RenderBox box) => MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );

    // Ukrainian has the longest gauge labels of the shipped languages.
    for (final language in ['en', 'de', 'uk']) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final (kcalLeft, kilojoules, digits) in [
          (1021.0, false, '1021'),
          (-12345.0, false, '12345'),
          (-12345.0, true, '51651'),
        ]) {
          testWidgets('$digits${kilojoules ? ' kJ' : ' kcal'} stays whole '
              'inside the ring: $language, ${scale}x', (tester) async {
            tester.view.physicalSize = const Size(320, 2000);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            await tester.pumpWidget(
              ChangeNotifierProvider(
                create: (_) => EnergyUnitProvider(usesKilojoules: kilojoules),
                child: MaterialApp(
                  theme: buildAppTheme(AppPalette.light),
                  locale: Locale(language),
                  localizationsDelegates: S.localizationsDelegates,
                  supportedLocales: S.supportedLocales,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!,
                  ),
                  home: Scaffold(
                    body: SingleChildScrollView(
                      child: DashboardWidget(
                        totalKcalSupplied: 2800,
                        totalKcalBurned: 200,
                        totalKcalDaily: 2500,
                        totalKcalLeft: kcalLeft,
                        totalCarbsIntake: 100,
                        totalFatsIntake: 30,
                        totalProteinsIntake: 60,
                        totalCarbsGoal: 375,
                        totalFatsGoal: 69,
                        totalProteinsGoal: 93,
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);

            // The ring is 180 across and drawn 16 thick.
            final ring = tester.getRect(
              find.byWidgetPredicate(
                (widget) =>
                    widget is Semantics &&
                    widget.properties.identifier == 'home-kcal-gauge',
              ),
            );
            expect(ring.size, const Size(180, 180));
            final hole = ring.deflate(16);

            final counterFinder = find.byType(AnimatedFlipCounter);
            expect(
              tester.widget<AnimatedFlipCounter>(counterFinder).value,
              int.parse(digits),
            );
            // Each digit is its own fixed-width box, so the row that holds
            // them can be cut off while every digit is still in the tree.
            final digitBoxes = [
              for (final box in tester.renderObjectList<RenderBox>(
                find.descendant(
                  of: counterFinder,
                  matching: find.byType(Stack),
                ),
              ))
                onScreen(box),
            ];
            expect(digitBoxes, hasLength(digits.length));

            final strings = lookupS(Locale(language));
            final label = tester.renderObject<RenderParagraph>(
              find.text(
                kilojoules
                    ? '${strings.kjLabel} ${strings.energyTooMuchLabel}'
                    : kcalLeft < 0
                    ? strings.kcalTooMuchLabel
                    : strings.kcalLeftLabel,
              ),
            );
            final labelBox = onScreen(label);

            for (final box in [...digitBoxes, labelBox]) {
              expect(box.left, greaterThanOrEqualTo(hole.left));
              expect(box.right, lessThanOrEqualTo(hole.right));
              expect(box.top, greaterThanOrEqualTo(hole.top));
              expect(box.bottom, lessThanOrEqualTo(hole.bottom));
            }

            // Fitting the ring never costs more than the enlargement: 36 and
            // 14 are the two font sizes at normal text size.
            final shrink = labelBox.width / label.size.width;
            expect(scale * shrink, greaterThanOrEqualTo(1));
            if (scale == 1) {
              expect(shrink, moreOrLessEquals(1));
              expect(digitBoxes.first.height, moreOrLessEquals(36));
              expect(labelBox.height, moreOrLessEquals(20));
              expect(
                (digitBoxes.first.top + labelBox.bottom) / 2,
                moreOrLessEquals(ring.center.dy),
              );
            }
          });
        }
      }
    }
  });
}
