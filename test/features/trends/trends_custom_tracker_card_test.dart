import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/custom_tracker_trend_card.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/seeded_trends_bloc.dart';
import '../../helpers/test_l10n.dart';
import '../../helpers/trends_tiles.dart';

// #1304: one tile and page on Trends for how often the picked custom tracker was
// logged on each day. A day without an entry is "nothing logged", not a 0.

final _today = DateTime(2026, 6, 15);

CustomTrackerCountsEntity _tracker(
  String id,
  Map<String, int> countByDay, {
  String? name,
}) => CustomTrackerCountsEntity(
  tracker: CustomTrackerEntity(
    id: id,
    name: name ?? id,
    icon: CustomTrackerIcon.cup,
    createdAt: DateTime(2026),
  ),
  countByDay: countByDay,
);

TrendsLoaded _state(
  List<CustomTrackerCountsEntity> trackers, {
  int windowDays = 7,
  int dayStartMinutes = 0,
}) => TrendsLoaded(
  rangeDays: windowDays,
  windowDays: windowDays,
  days: const [],
  priorWeek: const [],
  weight: const [],
  bodyWeightUnit: BodyWeightUnit.kg,
  targetWeightKg: null,
  waterByDay: const {},
  waterGoalMl: 2000,
  dayStartMinutes: dayStartMinutes,
  customTrackers: trackers,
);

Future<SeededTrendsBloc> _pump(
  WidgetTester tester,
  TrendsLoaded state, {
  Size surface = const Size(400, 3000),
  double textScale = 1,
  DateTime? now,
  bool open = true,
}) async {
  tester.view.physicalSize = surface;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  DayBoundaryCalc.clock = () => now ?? _today.copyWith(hour: 12);
  final bloc = SeededTrendsBloc(state);
  locator.registerSingleton<TrendsBloc>(bloc);
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(usesKilojoules: false),
      child: MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: child!,
        ),
        home: const Scaffold(body: TrendsPage()),
      ),
    ),
  );
  await tester.pump();
  if (open) await openTrendsTile(tester, 'custom-trackers');
  return bloc;
}

final _card = find.byType(CustomTrackerTrendCard);

final _tile = trendsTile('custom-trackers');

Finder _inTile(String text) =>
    find.descendant(of: _tile, matching: find.text(text));

Finder _inCard(Finder finder) => find.descendant(of: _card, matching: finder);

LineChartData _chart(WidgetTester tester) =>
    tester.widget<LineChart>(_inCard(find.byType(LineChart))).data;

/// The height of each day's bar; null where no bar is drawn.
List<int?> _bars(WidgetTester tester) {
  final line = _chart(tester).lineBarsData.single;
  final bars = line.belowBarData.spotsLine;
  return [
    for (final spot in line.spots)
      bars.show && bars.checkToShowSpotLine(spot) ? spot.y.toInt() : null,
  ];
}

/// What a touch on day [index] shows.
String _tooltip(WidgetTester tester, int index) {
  final data = _chart(tester);
  final line = data.lineBarsData.single;
  return data.lineTouchData.touchTooltipData
      .getTooltipItems([LineBarSpot(line, 0, line.spots[index])])
      .single!
      .text;
}

Future<void> _pick(WidgetTester tester, String name) async {
  await tester.tap(_inCard(find.byType(DropdownButton<String>)));
  await tester.pumpAndSettle();
  // The menu builds only the entries in view.
  await tester.scrollUntilVisible(
    find.text(name),
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await locator.reset();
  });

  testWidgets('without a tracker, or switched off, there is no trace of them', (
    tester,
  ) async {
    await _pump(tester, _state([]), open: false);

    expect(trendsTile('water'), findsOneWidget);
    expect(_tile, findsNothing);
    expect(find.text(l10nEn.customTrackersLabel), findsNothing);
  });

  testWidgets('a bar for each day with an entry, and a gap that is not called '
      '0', (tester) async {
    await _pump(
      tester,
      _state([
        _tracker('Tea', {
          '2026-06-08': 9, // the day before the window
          '2026-06-09': 1,
          '2026-06-12': 3,
          '2026-06-15': 2,
          '2026-06-16': 9, // logged east of here, on a day still to come
        }),
      ]),
    );

    expect(_bars(tester), [1, null, null, 3, null, null, 2]);
    expect(_tooltip(tester, 3), 'Fri, Jun 12: 3 entries');
    expect(_tooltip(tester, 0), 'Tue, Jun 9: 1 entry');
    expect(_tooltip(tester, 1), 'Wed, Jun 10: Nothing logged');
    expect(
      _inCard(find.text('Entries on 3 of 7 days. Most on one day: 3.')),
      findsOneWidget,
    );
    expect(
      _inCard(find.text(l10nEn.customTrackerChartGapNote)),
      findsOneWidget,
    );
  });

  testWidgets('a touch on the chart shows the nearest day', (tester) async {
    await _pump(
      tester,
      _state([
        _tracker('Tea', {'2026-06-12': 3}),
      ]),
    );
    final chart = tester.getRect(_inCard(find.byType(LineChart)));

    final finger = await tester.startGesture(chart.center);
    await tester.pump(const Duration(milliseconds: 200));
    final shown = _chart(tester).showingTooltipIndicators;
    expect(shown.single.showingSpots.single.x, 3);
    expect(tester.takeException(), isNull);
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('an entry on every day needs no note about gaps', (tester) async {
    await _pump(
      tester,
      _state([
        _tracker('Tea', {
          for (var d = 9; d <= 15; d++) '2026-06-${'$d'.padLeft(2, '0')}': 1,
        }),
      ]),
    );

    expect(_bars(tester), everyElement(1));
    expect(_inCard(find.text(l10nEn.customTrackerChartGapNote)), findsNothing);
  });

  testWidgets('a tracker with nothing in the period says so, without a chart', (
    tester,
  ) async {
    await _pump(
      tester,
      _state([
        _tracker('Tea', {'2026-05-01': 4}),
      ]),
    );

    expect(
      _inCard(find.text(l10nEn.customTrackerPeriodEmptyLabel)),
      findsOneWidget,
    );
    expect(_inCard(find.byType(LineChart)), findsNothing);
    expect(_inCard(find.textContaining('0')), findsNothing);
  });

  testWidgets('one of many trackers can be picked, stays picked under a new '
      'name, and gives way when it is deleted', (tester) async {
    final others = [
      for (var i = 1; i <= 60; i++) _tracker('$i', const {}, name: 'No. $i'),
    ];
    final bloc = await _pump(
      tester,
      _state([
        ...others,
        _tracker('tea', {'2026-06-15': 5}, name: 'Tea'),
      ]),
      surface: const Size(400, 900),
    );
    expect(_inCard(find.text('No. 1')), findsOneWidget);

    await _pick(tester, 'Tea');
    expect(_bars(tester).last, 5);

    bloc.show(
      _state([
        ...others,
        _tracker('tea', {'2026-06-15': 6}, name: 'Green tea'),
      ]),
    );
    await tester.pumpAndSettle();
    expect(_bars(tester).last, 6);

    bloc.show(_state(others));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_inCard(find.byType(LineChart)), findsNothing);
    expect(
      _inCard(find.text(l10nEn.customTrackerPeriodEmptyLabel)),
      findsOneWidget,
    );
  });

  testWidgets('the tile shows the picked tracker as its page does, and the '
      'pick outlives the page', (tester) async {
    await _pump(
      tester,
      _state([
        _tracker('a', {'2026-06-15': 1}, name: 'Coffee'),
        _tracker('b', {
          '2026-06-08': 9, // the day before the window
          '2026-06-12': 3,
          '2026-06-15': 2,
        }, name: 'Tea'),
        _tracker('c', {'2026-05-01': 4}, name: 'Walk'),
      ]),
      open: false,
    );
    expect(_inTile('Coffee'), findsOneWidget);
    expect(_inTile(l10nEn.customTrackerEntryCountLabel(1)), findsOneWidget);

    await openTrendsTile(tester, 'custom-trackers');
    await _pick(tester, 'Tea');
    final summary = l10nEn.customTrackerChartSummary(2, 7, 3);
    expect(_inCard(find.text(summary)), findsOneWidget);
    await closeTrendsPage(tester);
    expect(_inTile('Tea'), findsOneWidget);
    expect(_inTile(l10nEn.customTrackerEntryCountLabel(5)), findsOneWidget);
    expect(_inTile(summary), findsOneWidget);

    await openTrendsTile(tester, 'custom-trackers');
    expect(_bars(tester).last, 2);

    // Nothing in the range: no 0 on the tile either.
    await _pick(tester, 'Walk');
    await closeTrendsPage(tester);
    expect(_inTile('–'), findsOneWidget);
    expect(_inTile(l10nEn.customTrackerPeriodEmptyLabel), findsOneWidget);
    expect(
      find.descendant(of: _tile, matching: find.textContaining('0')),
      findsNothing,
    );
  });

  testWidgets('an open page survives the last tracker going', (tester) async {
    final bloc = await _pump(
      tester,
      _state([
        _tracker('Tea', {'2026-06-15': 1}),
      ]),
    );

    bloc.show(_state([]));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_card, findsNothing);
    await closeTrendsPage(tester);
    expect(_tile, findsNothing);
  });

  testWidgets('a touch marks a day with an entry, and puts no point at 0 on '
      'one without', (tester) async {
    await _pump(
      tester,
      _state([
        _tracker('Tea', {'2026-06-12': 3}),
      ]),
    );
    final data = _chart(tester);
    final marks = data.lineTouchData.getTouchedSpotIndicator(
      data.lineBarsData.single,
      [2, 3],
    );

    expect(marks.first, isNull);
    final line = data.lineBarsData.single;
    final dot =
        marks.last!.touchedSpotDotData.getDotPainter(line.spots[3], 0, line, 3)
            as FlDotCirclePainter;
    expect(dot.color, Theme.of(tester.element(_card)).colorScheme.primary);
  });

  testWidgets('one colour for a low and a very high count', (tester) async {
    await _pump(
      tester,
      _state([
        _tracker('Tea', {'2026-06-14': 1, '2026-06-15': 12345}),
      ]),
    );

    // The low day's bar still has to be seen: a gap means nothing logged.
    expect(_bars(tester).take(5), everyElement(isNull));
    expect(_bars(tester)[5]! / _chart(tester).maxY, greaterThan(0.02));
    expect(_bars(tester)[6], 12345);
    expect(_chart(tester).maxY, greaterThan(12345));
    expect(_tooltip(tester, 5), 'Sun, Jun 14: 1 entry');
    expect(_tooltip(tester, 6), 'Mon, Jun 15: 12345 entries');
    final line = _chart(tester).lineBarsData.single;
    expect(
      line.belowBarData.spotsLine.flLineStyle.color,
      Theme.of(tester.element(_card)).colorScheme.primary,
    );
    // No goal and no average to be above or below.
    expect(_chart(tester).extraLinesData.horizontalLines, isEmpty);
  });

  testWidgets('before "Day starts at" the last bar is still yesterday\'s', (
    tester,
  ) async {
    await _pump(
      tester,
      _state([
        _tracker('Tea', {'2026-06-14': 2, '2026-06-15': 7}),
      ], dayStartMinutes: 4 * 60),
      now: _today.copyWith(hour: 3, minute: 59),
    );

    expect(_bars(tester).last, 2);
    expect(_tooltip(tester, 6), 'Sun, Jun 14: 2 entries');
  });

  // Berlin's clock changes; run in that zone by `just test_dst`.
  for (final (today, days) in [
    (DateTime(2026, 3, 31), ['2026-03-28', '2026-03-29', '2026-03-30']),
    (DateTime(2026, 10, 27), ['2026-10-24', '2026-10-25', '2026-10-26']),
  ]) {
    testWidgets('no day is lost or doubled around ${days[1]}', (tester) async {
      await _pump(
        tester,
        _state([
          _tracker('Tea', {for (final (i, day) in days.indexed) day: i + 1}),
        ]),
        now: today.copyWith(hour: 12),
      );

      expect(_bars(tester), [null, null, null, 1, 2, 3, null]);
    });
  }

  testWidgets('ten years of days fit, each bar at least a pixel wide', (
    tester,
  ) async {
    await _pump(
      tester,
      _state([
        _tracker('Tea', {'2016-06-20': 1, '2026-06-15': 2}),
      ], windowDays: 3650),
    );

    expect(tester.takeException(), isNull);
    expect(_bars(tester).nonNulls, [1, 2]);
    final bars = _chart(tester).lineBarsData.single.belowBarData.spotsLine;
    expect(bars.flLineStyle.strokeWidth, 1);
  });

  testWidgets('large text and a very long name fit a narrow screen', (
    tester,
  ) async {
    const name = 'Kopfschmerztablette nach dem Mittagessen';
    expect(name.length, CustomTrackerEntity.maxNameLength);
    final trackers = [
      _tracker('a', {'2026-06-15': 1}, name: name),
      _tracker('b', {}, name: 'Tea'),
    ];
    await _pump(
      tester,
      _state(trackers),
      surface: const Size(320, 1200),
      textScale: 3,
    );
    expect(_inCard(find.byType(LineChart)), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _pick(tester, 'Tea');
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 1.4, 2.0]) {
    testWidgets('the tile fits a 360x640 phone at ${scale}x', (tester) async {
      await _pump(
        tester,
        _state([
          _tracker('a', {
            '2026-06-14': 12345,
            '2026-06-15': 12345,
          }, name: 'Kopfschmerztablette nach Mittag'),
        ], windowDays: 365),
        surface: const Size(360, 640),
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
      await closeTrendsPage(tester);
      expect(
        _inTile(l10nEn.customTrackerEntryCountLabel(24690)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a screen reader gets a week day by day, and the summary of a '
      'longer period', (tester) async {
    final semantics = tester.ensureSemantics();
    final tea = _tracker('Tea', {'2026-06-12': 3, '2026-06-15': 1});
    final bloc = await _pump(tester, _state([tea]));

    expect(
      find.bySemanticsLabel(
        'Tea\n'
        'Tue, Jun 9: Nothing logged\n'
        'Wed, Jun 10: Nothing logged\n'
        'Thu, Jun 11: Nothing logged\n'
        'Fri, Jun 12: 3 entries\n'
        'Sat, Jun 13: Nothing logged\n'
        'Sun, Jun 14: Nothing logged\n'
        'Mon, Jun 15: 1 entry',
      ),
      findsOneWidget,
    );

    bloc.show(_state([tea], windowDays: 30));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Nothing logged')), findsNothing);
    expect(
      find.bySemanticsLabel(
        RegExp(r'Entries on 2 of 30 days\. Most on one day: 3\.'),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });
}
