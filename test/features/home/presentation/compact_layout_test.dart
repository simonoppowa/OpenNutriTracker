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

/// Measured on `develop` without the compact layout (#1758), since #589 with
/// macro tiles that shrink their text to one line: how far the day scrolls,
/// the top and bottom of the first activity and of the first food, and the top
/// of the last "+" row.
const _before = <(DayScreen, Size, double, List<double>)>[
  (DayScreen.home, Size(320, 568), 1, [1789, 691, 777, 911, 997, 2173]),
  (
    DayScreen.home,
    Size(320, 568),
    1.3,
    [1823.38, 725.38, 811.38, 945.38, 1031.38, 2207.38],
  ),
  (
    DayScreen.home,
    Size(320, 568),
    2,
    [2165.87, 800.87, 933.87, 1087.87, 1187.87, 2549.87],
  ),
  (DayScreen.home, Size(360, 800), 1, [1510, 644, 730, 864, 950, 2126]),
  (DayScreen.home, Size(360, 800), 1.3, [1593, 727, 813, 947, 1033, 2209]),
  (
    DayScreen.home,
    Size(360, 800),
    2,
    [1923.77, 805.77, 914.77, 1068.77, 1168.77, 2539.77],
  ),
  (DayScreen.home, Size(393, 852), 1, [1458, 644, 730, 864, 950, 2126]),
  (DayScreen.home, Size(393, 852), 1.3, [1487, 673, 759, 893, 979, 2155]),
  (
    DayScreen.home,
    Size(393, 852),
    2,
    [1905.82, 809.82, 918.82, 1072.82, 1181.82, 2573.82],
  ),
  (DayScreen.home, Size(412, 915), 1, [1395, 644, 730, 864, 950, 2126]),
  (DayScreen.home, Size(412, 915), 1.3, [1424, 673, 759, 893, 979, 2155]),
  (
    DayScreen.home,
    Size(412, 915),
    2,
    [1860.15, 812.15, 921.15, 1075.15, 1184.15, 2591.15],
  ),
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

/// The top of every text and icon at 393 dp and 1x text, also measured on
/// `develop`. It pins the gaps inside the cards, which [_before] cannot see.
const _textTopsBefore = {
  DayScreen.home: [
    82.5,
    81,
    84,
    82.5,
    81,
    82.5,
    160,
    194,
    218,
    160,
    194,
    218,
    312,
    312,
    348,
    312,
    348,
    312,
    348,
    350,
    485,
    534,
    485,
    534,
    485,
    534,
    600,
    598.5,
    600,
    675,
    667.5,
    689.5,
    678.5,
    746,
    822,
    818.5,
    815,
    820,
    895,
    887.5,
    909.5,
    898.5,
    895,
    981,
    973.5,
    995.5,
    984.5,
    981,
    1067,
    1059.5,
    1081.5,
    1070.5,
    1067,
    1138,
    1214,
    1210.5,
    1207,
    1212,
    1287,
    1279.5,
    1301.5,
    1290.5,
    1287,
    1373,
    1365.5,
    1387.5,
    1376.5,
    1373,
    1444,
    1520,
    1516.5,
    1513,
    1518,
    1593,
    1585.5,
    1607.5,
    1596.5,
    1593,
    1679,
    1671.5,
    1693.5,
    1682.5,
    1679,
    1765,
    1757.5,
    1779.5,
    1768.5,
    1765,
    1836,
    1912,
    1908.5,
    1905,
    1910,
    1985,
    1977.5,
    1999.5,
    1988.5,
    1985,
    2071,
    2063.5,
    2085.5,
    2074.5,
    2071,
    2142,
  ],
  DayScreen.diary: [
    97,
    98,
    97,
    143,
    143,
    143,
    143,
    143,
    143,
    143,
    176,
    176,
    176,
    176,
    176,
    176,
    176,
    228,
    228,
    228,
    228,
    228,
    228,
    228,
    280,
    280,
    280,
    280,
    280,
    280,
    280,
    332,
    332,
    332,
    332,
    332,
    332,
    332,
    384,
    384,
    384,
    384,
    384,
    384,
    384,
    436,
    436,
    436,
    436,
    436,
    436,
    436,
    505,
    577,
    636,
    656,
    636,
    656,
    636,
    656,
    723,
    724,
    723,
    804,
    802.5,
    804,
    879,
    871.5,
    893.5,
    882.5,
    950,
    1026,
    1022.5,
    1019,
    1024,
    1024,
    1099,
    1091.5,
    1113.5,
    1102.5,
    1099,
    1185,
    1177.5,
    1199.5,
    1188.5,
    1185,
    1271,
    1263.5,
    1285.5,
    1274.5,
    1271,
    1342,
    1418,
    1414.5,
    1411,
    1416,
    1416,
    1491,
    1483.5,
    1505.5,
    1494.5,
    1491,
    1577,
    1569.5,
    1591.5,
    1580.5,
    1577,
    1648,
    1724,
    1720.5,
    1717,
    1722,
    1722,
    1797,
    1789.5,
    1811.5,
    1800.5,
    1797,
    1883,
    1875.5,
    1897.5,
    1886.5,
    1883,
    1969,
    1961.5,
    1983.5,
    1972.5,
    1969,
    2040,
    2116,
    2112.5,
    2109,
    2114,
    2114,
    2189,
    2181.5,
    2203.5,
    2192.5,
    2189,
    2275,
    2267.5,
    2289.5,
    2278.5,
    2275,
    2346,
  ],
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
          expect(
            [
              scroll,
              activity.top,
              activity.bottom,
              food.top,
              food.bottom,
              tester.getRect(find.byType(PlaceholderCard).last).top,
            ],
            [for (final y in expected) moreOrLessEquals(y, epsilon: 0.1)],
          );
        }
      });
    }
  });

  for (final MapEntry(key: screen, value: expected)
      in _textTopsBefore.entries) {
    testWidgets('switched off, no text moves on ${screen.name}', (
      tester,
    ) async {
      await pumpDayScreen(tester, screen, size: _tall(const Size(393, 852)));
      expect([
        for (final text in _paragraphsIn(find.byType(MaterialApp)).evaluate())
          double.parse(
            (text.renderObject! as RenderBox)
                .localToGlobal(Offset.zero)
                .dy
                .toStringAsFixed(2),
          ),
      ], expected);
    });
  }

  group('switched on', () {
    // The same ten foods and one activity in both layouts.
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

      for (final (size, textScale, locale) in const [
        (Size(393, 852), 1.0, Locale('en')),
        (Size(320, 568), 1.0, Locale('de')),
        (Size(320, 568), 2.0, Locale('de')),
      ]) {
        testWidgets('numbers keep their right edge on ${screen.name}, $size at '
            '${textScale}x text in $locale', (tester) async {
          // The food rows, the activity row and the four section headers.
          Future<List<double>> rightEdges({required bool compact}) async {
            await pumpDayScreen(
              tester,
              screen,
              size: _tall(size),
              textScale: textScale,
              compact: compact,
              locale: locale,
            );
            final numbers = find.descendant(
              of: find.byWidgetPredicate(
                (w) => w is IntakeVerticalList || w is ActivityVerticalList,
              ),
              matching: find.textContaining('kcal'),
            );
            expect(numbers, findsNWidgets(15));
            return [
              for (var i = 0; i < 15; i++) tester.getRect(numbers.at(i)).right,
            ];
          }

          final normal = await rightEdges(compact: false);
          expect(await rightEdges(compact: true), normal);
        });
      }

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
  });

  // The normal gap has always been two short of the row.
  for (final (compact, jump) in [(false, 2.0), (true, 0.0)]) {
    testWidgets('a dragged food moves the next one up by $jump, compact: '
        '$compact', (tester) async {
      await pumpDayScreen(
        tester,
        DayScreen.home,
        size: _tall(const Size(393, 852)),
        compact: compact,
      );
      final second = find.widgetWithText(IntakeCard, 'Banana');
      final before = tester.getRect(second);
      final drag = await tester.startGesture(
        tester.getCenter(find.text('Porridge')),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(tester.getRect(second), before.translate(0, -jump));
      // Dropped where nothing takes it.
      await drag.moveTo(const Offset(20, 20));
      await drag.up();
      await tester.pumpAndSettle();
    });
  }
}
