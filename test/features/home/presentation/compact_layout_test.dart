import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_card.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_vertial_list.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_card.dart';
import 'package:opennutritracker/core/presentation/widgets/placeholder_card.dart';
import 'package:opennutritracker/features/home/presentation/widgets/first_log_hint.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';

import '../../../helpers/day_screens.dart';

/// Measured on `develop` without the compact layout (#1758), since #589 with
/// macro tiles that shrink their text to one line, and since #1299 with the
/// burned energy beside the Activity heading, which shrinks to fit at a large
/// font: how far the day scrolls, the top and bottom of the first activity and
/// of the first food, and the top of the last "+" row.
const _before = <(DayScreen, Size, double, List<double>)>[
  (
    DayScreen.home,
    Size(320, 568),
    1,
    [1854.86, 726.86, 812.86, 946.86, 1032.86, 2222.86],
  ),
  (
    DayScreen.home,
    Size(320, 568),
    1.3,
    [2174.71, 764.71, 850.71, 1024.71, 1110.71, 2542.71],
  ),
  (DayScreen.home, Size(320, 568), 2, [3538, 1151, 1284, 1574, 1719, 3906]),
  (DayScreen.home, Size(360, 800), 1, [1539, 673, 759, 893, 979, 2155]),
  (
    DayScreen.home,
    Size(360, 800),
    1.3,
    [1766.71, 764.71, 850.71, 1002.71, 1088.71, 2366.71],
  ),
  (DayScreen.home, Size(360, 800), 2, [3072, 1151, 1260, 1482, 1645, 3672]),
  (DayScreen.home, Size(393, 852), 1, [1487, 673, 759, 893, 979, 2155]),
  (DayScreen.home, Size(393, 852), 1.3, [1533, 695, 781, 915, 1001, 2201]),
  (DayScreen.home, Size(393, 852), 2, [2859, 1156, 1265, 1487, 1596, 3511]),
  (DayScreen.home, Size(412, 915), 1, [1424, 673, 759, 893, 979, 2155]),
  (DayScreen.home, Size(412, 915), 1.3, [1446, 695, 781, 915, 1001, 2177]),
  (DayScreen.home, Size(412, 915), 2, [2688, 1156, 1265, 1487, 1596, 3403]),
  (DayScreen.home, Size(768, 1024), 1, [1315, 673, 759, 893, 979, 2155]),
  (DayScreen.home, Size(768, 1024), 1.3, [1337, 695, 781, 915, 1001, 2177]),
  (DayScreen.home, Size(768, 1024), 2, [2044, 1053, 1162, 1316, 1425, 2868]),
  (DayScreen.diary, Size(320, 568), 1, [2099, 923, 1009, 1163, 1249, 2499]),
  (DayScreen.diary, Size(320, 568), 1.3, [2334, 956, 1042, 1216, 1302, 2734]),
  (DayScreen.diary, Size(320, 568), 2, [3646, 1291, 1424, 1714, 1859, 4046]),
  (DayScreen.diary, Size(360, 800), 1, [1758, 896, 982, 1119, 1205, 2390]),
  (DayScreen.diary, Size(360, 800), 1.3, [2021, 963, 1049, 1223, 1309, 2653]),
  (DayScreen.diary, Size(360, 800), 2, [3359, 1198, 1307, 1597, 1760, 3991]),
  (DayScreen.diary, Size(393, 852), 1, [1694, 896, 982, 1116, 1202, 2378]),
  (DayScreen.diary, Size(393, 852), 1.3, [1945, 963, 1049, 1223, 1309, 2629]),
  (DayScreen.diary, Size(393, 852), 2, [2881, 1210, 1319, 1541, 1650, 3565]),
  (DayScreen.diary, Size(412, 915), 1, [1631, 896, 982, 1116, 1202, 2378]),
  (DayScreen.diary, Size(412, 915), 1.3, [1735, 928, 1014, 1166, 1252, 2482]),
  (DayScreen.diary, Size(412, 915), 2, [2718, 1218, 1327, 1549, 1658, 3465]),
  (DayScreen.diary, Size(768, 1024), 1, [1522, 896, 982, 1116, 1202, 2378]),
  (DayScreen.diary, Size(768, 1024), 1.3, [1554, 928, 1014, 1148, 1234, 2410]),
  (DayScreen.diary, Size(768, 1024), 2, [2134, 1175, 1284, 1438, 1547, 2990]),
];

final _longGermanDay = <IntakeTypeEntity, List<String>>{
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
    93,
    127,
    151,
    93,
    127,
    151,
    245,
    245,
    281,
    245,
    281,
    245,
    281,
    283,
    379,
    378,
    450,
    499,
    450,
    499,
    450,
    499,
    562,
    560.5,
    563.5,
    559,
    560.5,
    559,
    629,
    627.5,
    632.5,
    629,
    704,
    696.5,
    718.5,
    707.5,
    775,
    851,
    847.5,
    844,
    849,
    924,
    916.5,
    938.5,
    940,
    927.5,
    924,
    1010,
    1002.5,
    1024.5,
    1026,
    1013.5,
    1010,
    1096,
    1088.5,
    1110.5,
    1112,
    1099.5,
    1096,
    1167,
    1243,
    1239.5,
    1236,
    1241,
    1316,
    1308.5,
    1330.5,
    1332,
    1319.5,
    1316,
    1402,
    1394.5,
    1416.5,
    1418,
    1405.5,
    1402,
    1473,
    1549,
    1545.5,
    1542,
    1547,
    1622,
    1614.5,
    1636.5,
    1638,
    1625.5,
    1622,
    1708,
    1700.5,
    1722.5,
    1724,
    1711.5,
    1708,
    1794,
    1786.5,
    1808.5,
    1810,
    1797.5,
    1794,
    1865,
    1941,
    1937.5,
    1934,
    1939,
    2014,
    2006.5,
    2028.5,
    2030,
    2017.5,
    2014,
    2100,
    2092.5,
    2114.5,
    2116,
    2103.5,
    2100,
    2171,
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
    504,
    503,
    553,
    625,
    627.5,
    684,
    704,
    684,
    704,
    684,
    704,
    771,
    772,
    771,
    852,
    850.5,
    855.5,
    852,
    927,
    919.5,
    941.5,
    930.5,
    998,
    1074,
    1070.5,
    1067,
    1072,
    1072,
    1147,
    1139.5,
    1161.5,
    1163,
    1150.5,
    1147,
    1233,
    1225.5,
    1247.5,
    1249,
    1236.5,
    1233,
    1319,
    1311.5,
    1333.5,
    1335,
    1322.5,
    1319,
    1390,
    1466,
    1462.5,
    1459,
    1464,
    1464,
    1539,
    1531.5,
    1553.5,
    1555,
    1542.5,
    1539,
    1625,
    1617.5,
    1639.5,
    1641,
    1628.5,
    1625,
    1696,
    1772,
    1768.5,
    1765,
    1770,
    1770,
    1845,
    1837.5,
    1859.5,
    1861,
    1848.5,
    1845,
    1931,
    1923.5,
    1945.5,
    1947,
    1934.5,
    1931,
    2017,
    2009.5,
    2031.5,
    2033,
    2020.5,
    2017,
    2088,
    2164,
    2160.5,
    2157,
    2162,
    2162,
    2237,
    2229.5,
    2251.5,
    2253,
    2240.5,
    2237,
    2323,
    2315.5,
    2337.5,
    2339,
    2326.5,
    2323,
    2394,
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
      (DayScreen.home, 1487.0, 1057.0),
      (DayScreen.diary, 1694.0, 1292.0),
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
          // The food rows, the activity row and the five section headers.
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
            expect(numbers, findsNWidgets(16));
            return [
              for (var i = 0; i < 16; i++) tester.getRect(numbers.at(i)).right,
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
          await tester.scrollUntilVisible(find.byType(FirstLogHint), 100);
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
