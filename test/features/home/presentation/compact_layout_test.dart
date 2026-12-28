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
  (DayScreen.home, Size(320, 568), 1, [1865.86, 753.86, 839.86, 973.86, 1059.86, 2249.86]),
  (
    DayScreen.home,
    Size(320, 568),
    1.3,
    [2191.09, 797.09, 883.09, 1057.09, 1143.09, 2575.09],
  ),
  (DayScreen.home, Size(320, 568), 2, [3427, 1196, 1329, 1619, 1750, 3811]),
  (DayScreen.home, Size(360, 800), 1, [1566, 700, 786, 920, 1006, 2182]),
  (DayScreen.home, Size(360, 800), 1.3, [1784.71, 798.71, 884.71, 1036.71, 1122.71, 2400.71]),
  (DayScreen.home, Size(360, 800), 2, [2961, 1196, 1305, 1527, 1676, 3577]),
  (DayScreen.home, Size(393, 852), 1, [1514, 700, 786, 920, 1006, 2182]),
  (DayScreen.home, Size(393, 852), 1.3, [1567, 729, 815, 949, 1035, 2235]),
  (DayScreen.home, Size(393, 852), 2, [2883, 1196, 1305, 1527, 1636, 3551]),
  (DayScreen.home, Size(412, 915), 1, [1451, 700, 786, 920, 1006, 2182]),
  (DayScreen.home, Size(412, 915), 1.3, [1480, 729, 815, 949, 1035, 2211]),
  (DayScreen.home, Size(412, 915), 2, [2712, 1196, 1305, 1527, 1636, 3443]),
  (DayScreen.home, Size(768, 1024), 1, [1342, 700, 786, 920, 1006, 2182]),
  (DayScreen.home, Size(768, 1024), 1.3, [1371, 729, 815, 949, 1035, 2211]),
  (DayScreen.home, Size(768, 1024), 2, [2068, 1093, 1202, 1356, 1465, 2908]),
  (DayScreen.diary, Size(320, 568), 1, [2051, 875, 961, 1115, 1201, 2451]),
  (DayScreen.diary, Size(320, 568), 1.3, [2286, 908, 994, 1168, 1254, 2686]),
  (DayScreen.diary, Size(320, 568), 2, [3463, 1248, 1381, 1671, 1802, 3863]),
  (DayScreen.diary, Size(360, 800), 1, [1710, 848, 934, 1071, 1157, 2342]),
  (DayScreen.diary, Size(360, 800), 1.3, [1973, 915, 1001, 1175, 1261, 2605]),
  (DayScreen.diary, Size(360, 800), 2, [3176, 1155, 1264, 1554, 1703, 3808]),
  (DayScreen.diary, Size(393, 852), 1, [1646, 848, 934, 1068, 1154, 2330]),
  (DayScreen.diary, Size(393, 852), 1.3, [1897, 915, 1001, 1175, 1261, 2581]),
  (DayScreen.diary, Size(393, 852), 2, [2833, 1162, 1271, 1493, 1602, 3517]),
  (DayScreen.diary, Size(412, 915), 1, [1583, 848, 934, 1068, 1154, 2330]),
  (DayScreen.diary, Size(412, 915), 1.3, [1687, 880, 966, 1118, 1204, 2434]),
  (DayScreen.diary, Size(412, 915), 2, [2670, 1170, 1279, 1501, 1610, 3417]),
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
    454,
    453,
    541,
    590,
    541,
    590,
    541,
    590,
    656,
    654.5,
    656,
    731,
    723.5,
    745.5,
    734.5,
    802,
    878,
    874.5,
    871,
    876,
    951,
    943.5,
    965.5,
    954.5,
    951,
    1037,
    1029.5,
    1051.5,
    1040.5,
    1037,
    1123,
    1115.5,
    1137.5,
    1126.5,
    1123,
    1194,
    1270,
    1266.5,
    1263,
    1268,
    1343,
    1335.5,
    1357.5,
    1346.5,
    1343,
    1429,
    1421.5,
    1443.5,
    1432.5,
    1429,
    1500,
    1576,
    1572.5,
    1569,
    1574,
    1649,
    1641.5,
    1663.5,
    1652.5,
    1649,
    1735,
    1727.5,
    1749.5,
    1738.5,
    1735,
    1821,
    1813.5,
    1835.5,
    1824.5,
    1821,
    1892,
    1968,
    1964.5,
    1961,
    1966,
    2041,
    2033.5,
    2055.5,
    2044.5,
    2041,
    2127,
    2119.5,
    2141.5,
    2130.5,
    2127,
    2198,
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
    579.5,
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
      (DayScreen.home, 1514.0, 1076.0),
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
