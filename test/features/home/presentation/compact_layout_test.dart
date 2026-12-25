import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_card.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_vertial_list.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/empty_hint.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_card.dart';
import 'package:opennutritracker/core/presentation/widgets/placeholder_card.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';

import '../../../helpers/day_screens.dart';

/// Measured on `develop` before the compact layout existed (#1758): how far
/// the day scrolls, the top and bottom of the first activity and of the first
/// food, and the top of the last "+" row.
const _before = <(DayScreen, Size, double, List<double>)>[
  (DayScreen.home, Size(320, 568), 1, [1806, 708, 794, 928, 1014, 2190]),
  (DayScreen.home, Size(320, 568), 1.3, [1869, 771, 857, 991, 1077, 2253]),
  (DayScreen.home, Size(320, 568), 2, [2282, 917, 1050, 1204, 1304, 2666]),
  (DayScreen.home, Size(360, 800), 1, [1510, 644, 730, 864, 950, 2126]),
  (DayScreen.home, Size(360, 800), 1.3, [1615, 749, 835, 969, 1055, 2231]),
  (DayScreen.home, Size(360, 800), 2, [2000, 882, 991, 1145, 1245, 2616]),
  (DayScreen.home, Size(393, 852), 1, [1458, 644, 730, 864, 950, 2126]),
  (DayScreen.home, Size(393, 852), 1.3, [1487, 673, 759, 893, 979, 2155]),
  (DayScreen.home, Size(393, 852), 2, [1978, 882, 991, 1145, 1254, 2646]),
  (DayScreen.home, Size(412, 915), 1, [1395, 644, 730, 864, 950, 2126]),
  (DayScreen.home, Size(412, 915), 1.3, [1424, 673, 759, 893, 979, 2155]),
  (DayScreen.home, Size(412, 915), 2, [1930, 882, 991, 1145, 1254, 2661]),
  (DayScreen.home, Size(768, 1024), 1, [1286, 644, 730, 864, 950, 2126]),
  (DayScreen.home, Size(768, 1024), 1.3, [1315, 673, 759, 893, 979, 2155]),
  (DayScreen.home, Size(768, 1024), 2, [1720, 745, 854, 1008, 1117, 2560]),
  (DayScreen.diary, Size(320, 568), 1, [1957, 875, 961, 1095, 1181, 2357]),
  (DayScreen.diary, Size(320, 568), 1.3, [1997, 915, 1001, 1135, 1221, 2397]),
  (DayScreen.diary, Size(320, 568), 2, [2673, 1324, 1457, 1611, 1711, 3073]),
  (DayScreen.diary, Size(360, 800), 1, [1698, 848, 934, 1068, 1154, 2330]),
  (DayScreen.diary, Size(360, 800), 1.3, [1765, 915, 1001, 1135, 1221, 2397]),
  (DayScreen.diary, Size(360, 800), 2, [2327, 1225, 1334, 1488, 1588, 2959]),
  (DayScreen.diary, Size(393, 852), 1, [1646, 848, 934, 1068, 1154, 2330]),
  (DayScreen.diary, Size(393, 852), 1.3, [1713, 915, 1001, 1135, 1221, 2397]),
  (DayScreen.diary, Size(393, 852), 2, [2307, 1227, 1336, 1490, 1599, 2991]),
  (DayScreen.diary, Size(412, 915), 1, [1583, 848, 934, 1068, 1154, 2330]),
  (DayScreen.diary, Size(412, 915), 1.3, [1615, 880, 966, 1100, 1186, 2362]),
  (DayScreen.diary, Size(412, 915), 2, [2265, 1233, 1342, 1496, 1605, 3012]),
  (DayScreen.diary, Size(768, 1024), 1, [1474, 848, 934, 1068, 1154, 2330]),
  (DayScreen.diary, Size(768, 1024), 1.3, [1506, 880, 966, 1100, 1186, 2362]),
  (DayScreen.diary, Size(768, 1024), 2, [2086, 1127, 1236, 1390, 1499, 2942]),
];

const _longGermanDay = <IntakeTypeEntity, List<String>>{
  IntakeTypeEntity.breakfast: [
    'Haferflockenbrei mit Zwetschgenkompott und Haselnusskrokant',
    'Vollkornsonnenblumenkernbrötchen',
  ],
  IntakeTypeEntity.lunch: ['Kartoffelpüree'],
  IntakeTypeEntity.dinner: [
    'Rindfleischetikettierungsüberwachungsaufgabenübertragungsgesetz',
  ],
  IntakeTypeEntity.snack: ['Johannisbeerschorle, ungesüßt'],
};

/// Tall enough to build the whole day at once.
Size _tall(Size size) => Size(size.width, 5000);

Finder _paragraphsIn(Finder parent) => find.descendant(
  of: parent,
  matching: find.byWidgetPredicate((w) => w is RichText),
);

void main() {
  setUpAll(loadAppFont);

  group('switched off, nothing moves', () {
    for (final (screen, size, textScale, expected) in _before) {
      testWidgets('${screen.name}, $size at ${textScale}x text', (
        tester,
      ) async {
        // Off, and with no setting in the tree at all.
        for (final compact in [false, null]) {
          await pumpDayScreen(
            tester,
            screen,
            size: size,
            textScale: textScale,
            compact: compact,
          );
          final scroll = await scrollDistance(tester);
          await pumpDayScreen(
            tester,
            screen,
            size: _tall(size),
            textScale: textScale,
            compact: compact,
          );
          final activity = tester.getRect(find.byType(ActivityCard).first);
          final food = tester.getRect(find.byType(IntakeCard).first);
          expect([
            scroll,
            activity.top,
            activity.bottom,
            food.top,
            food.bottom,
            tester.getRect(find.byType(PlaceholderCard).last).top,
          ], expected);
        }
      });
    }
  });

  group('switched on', () {
    // The figures in the pull request: the same ten foods and one activity.
    for (final (screen, before, after) in [
      (DayScreen.home, 1458.0, 1020.0),
      (DayScreen.diary, 1646.0, 1244.0),
    ]) {
      testWidgets('a typical day scrolls less on ${screen.name}', (
        tester,
      ) async {
        await pumpDayScreen(tester, screen);
        expect(await scrollDistance(tester), before);
        await pumpDayScreen(tester, screen, compact: true);
        expect(await scrollDistance(tester), after);
        expect(after / before, lessThan(0.8));
      });
    }

    for (final screen in DayScreen.values) {
      for (final size in const [Size(320, 568), Size(393, 852)]) {
        for (final textScale in [1.0, 2.0]) {
          final name = '${screen.name}, $size at ${textScale}x text';

          testWidgets('tap targets stay 48 high: $name', (tester) async {
            await pumpDayScreen(
              tester,
              screen,
              size: _tall(size),
              textScale: textScale,
              compact: true,
            );
            final sections = find.byWidgetPredicate(
              (w) => w is IntakeVerticalList || w is ActivityVerticalList,
            );
            expect(sections, findsNWidgets(5));
            final targets = find.descendant(
              of: sections,
              matching: find.byWidgetPredicate(
                (w) => w is IconButton || (w is InkWell && w.onTap != null),
              ),
            );
            // Ten foods, one activity and five "+" rows at the least.
            expect(targets.evaluate().length, greaterThan(16));
            for (final target in targets.evaluate()) {
              // A button's own ink can be smaller than what takes the tap.
              final button = find.ancestor(
                of: find.byElementPredicate((e) => e == target),
                matching: find.byType(IconButton),
              );
              final box = button.evaluate().isEmpty
                  ? target
                  : button.evaluate().first;
              expect(
                (box.renderObject! as RenderBox).size.height,
                greaterThanOrEqualTo(48),
                reason: '${target.widget}',
              );
            }
          });

          testWidgets('long German texts fit: $name', (tester) async {
            Future<List<RenderParagraph>> show({required bool compact}) async {
              await pumpDayScreen(
                tester,
                screen,
                size: _tall(size),
                textScale: textScale,
                compact: compact,
                locale: const Locale('de'),
                meals: _longGermanDay,
              );
              expect(tester.takeException(), isNull);
              return [
                ...tester.renderObjectList<RenderParagraph>(
                  _paragraphsIn(find.byType(ListView)),
                ),
              ];
            }

            // Paragraphs of the page before cannot be measured any more.
            List<(double, bool)> measure(List<RenderParagraph> texts) => [
              for (final text in texts)
                (
                  text.textScaler.scale(text.text.style?.fontSize ?? 0),
                  text.didExceedMaxLines,
                ),
            ];
            final normal = measure(await show(compact: false));
            final compactTexts = await show(compact: true);
            final compact = measure(compactTexts);

            expect(compact, hasLength(normal.length));
            for (final (i, (fontSize, cut)) in compact.indexed) {
              final text = compactTexts[i].text.toPlainText();
              // A name that shrinks to fit has more room, not less.
              expect(
                fontSize,
                greaterThanOrEqualTo(normal[i].$1),
                reason: text,
              );
              if (cut) expect(normal[i].$2, isTrue, reason: text);
            }

            // Cards clip, so a text that is too tall would vanish silently.
            for (final type in [IntakeCard, ActivityCard]) {
              for (final row in find.byType(type).evaluate()) {
                final rowFinder = find.byElementPredicate((e) => e == row);
                final card = tester.getRect(
                  find.descendant(
                    of: rowFinder,
                    matching: find.byType(AppCard),
                  ),
                );
                for (final text in _paragraphsIn(rowFinder).evaluate()) {
                  final box = text.renderObject! as RenderBox;
                  final top = box.localToGlobal(Offset.zero).dy;
                  expect(top, greaterThanOrEqualTo(card.top));
                  expect(top + box.size.height, lessThanOrEqualTo(card.bottom));
                }
              }
            }
          });
        }
      }

      testWidgets('numbers keep their right edge on ${screen.name}', (
        tester,
      ) async {
        Future<Set<double>> rightEdges({required bool compact}) async {
          await pumpDayScreen(
            tester,
            screen,
            size: _tall(const Size(393, 852)),
            compact: compact,
          );
          final energies = find.descendant(
            of: find.byType(IntakeCard),
            matching: find.text('180 kcal'),
          );
          expect(energies, findsNWidgets(10));
          return {
            for (var i = 0; i < 10; i++) tester.getRect(energies.at(i)).right,
          };
        }

        final normal = await rightEdges(compact: false);
        expect(normal, hasLength(1));
        expect(await rightEdges(compact: true), normal);
      });

      testWidgets('an empty day fits on ${screen.name}', (tester) async {
        await pumpDayScreen(
          tester,
          screen,
          size: const Size(320, 568),
          textScale: 2,
          compact: true,
          meals: const {},
        );
        expect(tester.takeException(), isNull);
        await scrollDistance(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(IntakeCard), findsNothing);
        if (screen == DayScreen.home) {
          await tester.scrollUntilVisible(find.byType(EmptyHint), 100);
        }
      });

      testWidgets('the switch changes ${screen.name} while it is open', (
        tester,
      ) async {
        final layout = await pumpDayScreen(tester, screen);
        final normal = await scrollDistance(tester);
        final list = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        list.position.jumpTo(normal);
        await tester.pumpAndSettle();

        // From the very end of the longer page: the end moves up with it.
        layout.updateIsCompact(true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(list.position.pixels, lessThan(normal));
        expect(list.position.extentAfter, 0);
        expect(await scrollDistance(tester), lessThan(normal));

        layout.updateIsCompact(false);
        await tester.pumpAndSettle();
        expect(await scrollDistance(tester), normal);
      });
    }

    testWidgets('a dragged food leaves a gap as high as its row', (
      tester,
    ) async {
      await pumpDayScreen(
        tester,
        DayScreen.home,
        size: _tall(const Size(393, 852)),
        compact: true,
      );
      final second = find.widgetWithText(IntakeCard, 'Banana');
      final before = tester.getRect(second);
      final drag = await tester.startGesture(
        tester.getCenter(find.text('Porridge')),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(tester.getRect(second), before);
      // Dropped where nothing takes it.
      await drag.moveTo(const Offset(20, 20));
      await drag.up();
      await tester.pumpAndSettle();
    });
  });
}
