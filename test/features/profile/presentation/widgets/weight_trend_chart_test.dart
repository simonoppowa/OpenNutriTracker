import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/weight_trend_chart.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

// #1207: the chart's window is `windowDays` calendar days ending today, and
// one calendar day is one x unit. Entries are stored at local midnight, so
// a window built from `Duration(days: N)` lands an hour off midnight when a
// DST transition sits inside it — dropping that day's entry and shifting
// the earlier dots one step left of their labels.
//
// Dart's DateTime only knows the process zone and UTC — there is no way to
// build a local date in a zone the test picks — so the DST groups below can
// only exercise the transition under a zone that has one on the pinned
// dates. `just test` runs in the process zone (UTC on CI), where they skip
// with a reason rather than pass without proving anything; `just test_dst`
// reruns this file under Europe/Berlin, on CI too, so they execute. The
// first group runs everywhere.

WeightLogEntity _entry(DateTime date, double weightKg) =>
    WeightLogEntity(date: date, weightKg: weightKg);

/// One entry per calendar day from [first] to [last] inclusive, built with
/// the y/m/d constructor (the form every user-facing write site uses; the
/// demo seeder still subtracts a Duration) so the data itself never depends
/// on a day's length.
List<WeightLogEntity> _dailyEntries(DateTime first, DateTime last) {
  final entries = <WeightLogEntity>[];
  for (var i = 0; ; i++) {
    final day = DateTime(first.year, first.month, first.day + i);
    if (day.isAfter(last)) break;
    entries.add(_entry(day, 80 + (i % 3) * 0.5));
  }
  return entries;
}

/// Hours in the local calendar day that starts at [day]'s midnight: 24
/// normally, 25 on an autumn fall-back day, 23 on a spring-forward day.
int _hoursIn(DateTime day) =>
    DateTime(day.year, day.month, day.day + 1).difference(day).inHours;

String? _skipUnless(DateTime day, int hours, String what) =>
    _hoursIn(day) == hours
    ? null
    : 'no $what on $day in zone ${day.timeZoneName}; '
          'run `just test_dst` (TZ=Europe/Berlin)';

Future<void> _pump(
  WidgetTester tester, {
  required List<WeightLogEntity> entries,
  required int windowDays,
  VoidCallback? onShowAll,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: S.supportedLocales,
      home: Scaffold(
        body: WeightTrendChart(
          entries: entries,
          bodyWeightUnit: BodyWeightUnit.kg,
          targetWeightKg: null,
          windowDays: windowDays,
          onShowAll: onShowAll,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<LineChartData> _pumpChart(
  WidgetTester tester, {
  required List<WeightLogEntity> entries,
  required int windowDays,
}) async {
  await _pump(tester, entries: entries, windowDays: windowDays);
  return tester.widget<LineChart>(find.byType(LineChart)).data;
}

/// The date label the chart renders for x-axis value [x].
String _bottomLabel(LineChartData data, int x) {
  final titles = data.titlesData.bottomTitles.sideTitles;
  final widget = titles.getTitlesWidget(
    x.toDouble(),
    TitleMeta(
      min: data.minX,
      max: data.maxX,
      parentAxisSize: 400,
      axisPosition: 0,
      appliedInterval: titles.interval ?? 1,
      sideTitles: titles,
      formattedValue: '$x',
      axisSide: AxisSide.bottom,
      rotationQuarterTurns: 0,
    ),
  );
  return ((widget as Padding).child! as Text).data!;
}

String _mmmd(DateTime day) => DateFormat.MMMd('en').format(day);

/// The weight label the chart renders for y-axis value [y] (#1445).
String _leftLabel(LineChartData data, double y) {
  final titles = data.titlesData.leftTitles.sideTitles;
  final widget = titles.getTitlesWidget(
    y,
    TitleMeta(
      min: data.minY,
      max: data.maxY,
      parentAxisSize: 240,
      axisPosition: 0,
      appliedInterval: titles.interval ?? 1,
      sideTitles: titles,
      formattedValue: '$y',
      axisSide: AxisSide.left,
      rotationQuarterTurns: 0,
    ),
  );
  return (widget as Text).data!;
}

/// The weight labels the chart actually laid out on its y-axis, top to
/// bottom, each with where it sits (#1445). Unlike [_leftLabel], this sees
/// the labels fl_chart adds on its own, such as the axis endpoints.
List<(String, Rect)> _renderedLeftLabels(WidgetTester tester) {
  final texts = find.descendant(
    of: find.byType(LineChart),
    matching: find.byType(Text),
  );
  return [
    for (final element in texts.evaluate())
      if (double.tryParse((element.widget as Text).data ?? '') != null)
        (
          (element.widget as Text).data!,
          tester.getRect(find.byWidget(element.widget)),
        ),
  ]..sort((a, b) => a.$2.top.compareTo(b.$2.top));
}

/// Asserts the chart drew exactly the entries from [windowStart] through
/// [today], one x unit per calendar day with no gap, and that the labels
/// on the window's edges and on [checkDay] name the calendar days they
/// sit under.
void _expectCalendarWindow(
  LineChartData data, {
  required DateTime windowStart,
  required DateTime today,
  required int windowDays,
  required DateTime checkDay,
  required int checkX,
}) {
  // The raw readings are the first series; the moving-average overlay
  // (#1119) follows it.
  final spots = data.lineBarsData.first.spots;
  expect(
    spots,
    hasLength(windowDays),
    reason: 'every entry in the last $windowDays calendar days is drawn',
  );
  expect(
    spots.map((s) => s.x).toList(),
    [for (var i = 0; i < windowDays; i++) i.toDouble()],
    reason: 'one integer x per calendar day, no gap and no doubled day',
  );
  // Each moving-average point is anchored on an entry's date, in order,
  // dropping only leading entries with too few samples, so its x values
  // are the tail of the raw ones, including across a 23- or 25-hour day.
  final rawXs = spots.map((s) => s.x).toList();
  for (final ma in data.lineBarsData.skip(1)) {
    final maXs = ma.spots.map((s) => s.x).toList();
    expect(
      maXs,
      rawXs.sublist(rawXs.length - maXs.length),
      reason: 'the moving average sits on the same calendar-day x as its dot',
    );
  }
  expect(data.minX, 0);
  expect(data.maxX, (windowDays - 1).toDouble());
  expect(_bottomLabel(data, 0), _mmmd(windowStart));
  expect(_bottomLabel(data, windowDays - 1), _mmmd(today));
  expect(_bottomLabel(data, checkX), _mmmd(checkDay));
}

void main() {
  tearDown(() {
    WeightTrendChart.clock = DateTime.now;
  });

  group('calendar window (any zone)', () {
    testWidgets(
      'draws every entry of the last windowDays calendar days, one x per '
      'day, and drops the day before the window and the future',
      (tester) async {
        final today = DateTime(2026, 6, 15);
        WeightTrendChart.clock = () => DateTime(2026, 6, 15, 14, 30);
        const windowDays = 30;
        final windowStart = DateTime(2026, 5, 17);

        final entries = [
          _entry(DateTime(2026, 5, 16), 99), // the day before the window
          ..._dailyEntries(windowStart, today),
          _entry(DateTime(2026, 6, 16), 99), // tomorrow
        ];

        final data = await _pumpChart(
          tester,
          entries: entries,
          windowDays: windowDays,
        );

        _expectCalendarWindow(
          data,
          windowStart: windowStart,
          today: today,
          windowDays: windowDays,
          checkDay: DateTime(2026, 6, 1),
          checkX: 15,
        );
        expect(
          data.lineBarsData.first.spots.map((s) => s.y),
          isNot(contains(99.0)),
          reason: 'entries outside the window are not drawn',
        );
      },
    );
  });

  // #1749: with fewer than two readings in the window the chart always asked
  // to log at least two days, even on a log holding months of readings.
  group('empty state (#1749)', () {
    final today = DateTime(2026, 6, 15);
    final sparse = [
      _entry(DateTime(2026, 5, 16), 82),
      _entry(DateTime(2026, 5, 26), 81),
      _entry(DateTime(2026, 6, 5), 80.5),
    ];

    setUp(() => WeightTrendChart.clock = () => DateTime(2026, 6, 15, 9));

    void expectMessage(String message) {
      expect(find.byType(LineChart), findsNothing);
      expect(find.text(message), findsOneWidget);
    }

    testWidgets('one reading in the window points at the range, and a longer '
        'one draws them all', (tester) async {
      final entries = [...sparse, _entry(today, 80)];

      await _pump(tester, entries: entries, windowDays: 7);
      expectMessage(l10nEn.weightHistoryChartRangeEmptyState);

      final data = await _pumpChart(tester, entries: entries, windowDays: 90);
      expect(data.lineBarsData.first.spots, hasLength(4));
    });

    testWidgets('no reading in the window points at the range', (tester) async {
      await _pump(tester, entries: sparse, windowDays: 7);
      expectMessage(l10nEn.weightHistoryChartRangeEmptyState);
    });

    testWidgets('offers "All" only when that would bring readings back', (
      tester,
    ) async {
      final button = find.bySemanticsIdentifier('weight-chart-show-all');
      var taps = 0;
      void onShowAll() => taps++;

      await _pump(tester, entries: sparse, windowDays: 7, onShowAll: onShowAll);
      expect(button, findsOneWidget);
      await tester.tap(find.text(l10nEn.allItemsLabel));
      expect(taps, 1);

      // Nothing outside the window to show.
      await _pump(
        tester,
        entries: [_entry(today, 80)],
        windowDays: 7,
        onShowAll: onShowAll,
      );
      expect(button, findsNothing);

      // No longer range to go to.
      await _pump(tester, entries: sparse, windowDays: 7);
      expect(button, findsNothing);
    });

    testWidgets('keeps the height of the chart it stands in for', (
      tester,
    ) async {
      await _pump(tester, entries: sparse, windowDays: 90);
      final chart = tester.getSize(find.byKey(const Key('weightHistoryChart')));
      await _pump(tester, entries: sparse, windowDays: 7);
      final empty = tester.getSize(
        find.byKey(const Key('weightHistoryChartEmptyState')),
      );
      expect(empty.height, closeTo(chart.height, 8));
    });

    testWidgets('a single reading asks for more, in the window or before it', (
      tester,
    ) async {
      await _pump(tester, entries: [_entry(today, 80)], windowDays: 7);
      expectMessage(l10nEn.weightHistoryChartEmptyState);

      await _pump(tester, entries: [sparse.first], windowDays: 7);
      expectMessage(l10nEn.weightHistoryChartEmptyState);
    });

    testWidgets('a future reading, drawn in no range, does not count', (
      tester,
    ) async {
      final entries = [sparse.first, _entry(DateTime(2026, 6, 16), 80)];
      await _pump(tester, entries: entries, windowDays: 7);
      expectMessage(l10nEn.weightHistoryChartEmptyState);
    });
  });

  testWidgets('the empty-state text is not cut off at large text on a narrow '
      'screen (#1749)', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    WeightTrendChart.clock = () => DateTime(2026, 6, 15, 9);

    await _pump(
      tester,
      entries: [
        _entry(DateTime(2026, 5, 16), 82),
        _entry(DateTime(2026, 5, 26), 81),
      ],
      windowDays: 7,
    );

    final text = tester.renderObject<RenderBox>(
      find.text(l10nEn.weightHistoryChartRangeEmptyState),
    );
    expect(
      text.size.height,
      greaterThanOrEqualTo(text.getMinIntrinsicHeight(text.size.width)),
    );
  });

  group(
    'window spanning an autumn fall-back',
    () {
      // Europe/Berlin fell back on 2025-10-26. Pinning today to 2025-11-10
      // puts that day inside a 30-day window (2025-10-12 .. 2025-11-10).
      final today = DateTime(2025, 11, 10);
      final windowStart = DateTime(2025, 10, 12);
      final transition = DateTime(2025, 10, 26);
      const windowDays = 30;

      testWidgets(
        'keeps the entry on the window-start day and on the 25-hour day, '
        'with one x per calendar day and labels on their days',
        (tester) async {
          WeightTrendChart.clock = () => DateTime(2025, 11, 10, 9);
          final entries = _dailyEntries(windowStart, today);

          final data = await _pumpChart(
            tester,
            entries: entries,
            windowDays: windowDays,
          );

          _expectCalendarWindow(
            data,
            windowStart: windowStart,
            today: today,
            windowDays: windowDays,
            checkDay: transition,
            checkX: 14,
          );
          // The label after the transition: `windowStart + Duration` would
          // land at 23:00 the evening before and print Oct 29 here.
          expect(_bottomLabel(data, 18), _mmmd(DateTime(2025, 10, 30)));
        },
      );
    },
    skip: _skipUnless(DateTime(2025, 10, 26), 25, 'autumn fall-back'),
  );

  group(
    'window spanning a spring-forward',
    () {
      // Europe/Berlin springs forward on 2026-03-29. Pinning today to
      // 2026-04-10 puts that day inside a 30-day window (2026-03-12 ..
      // 2026-04-10).
      final today = DateTime(2026, 4, 10);
      final windowStart = DateTime(2026, 3, 12);
      final transition = DateTime(2026, 3, 29);
      const windowDays = 30;

      testWidgets('still maps one x per calendar day across the 23-hour day', (
        tester,
      ) async {
        WeightTrendChart.clock = () => DateTime(2026, 4, 10, 9);
        final entries = _dailyEntries(windowStart, today);

        final data = await _pumpChart(
          tester,
          entries: entries,
          windowDays: windowDays,
        );

        _expectCalendarWindow(
          data,
          windowStart: windowStart,
          today: today,
          windowDays: windowDays,
          checkDay: transition,
          checkX: 17,
        );
        // A wall-clock `difference().inDays` from the calendar window
        // start would put every dot after the transition one step left.
        expect(_bottomLabel(data, 24), _mmmd(DateTime(2026, 4, 5)));
      });
    },
    skip: _skipUnless(DateTime(2026, 3, 29), 23, 'spring-forward'),
  );

  // #1445: for a narrow weight range the auto-ticks landed within one unit
  // of each other and the zero-decimal label rounded them to the same
  // whole number ("63, 63, 62, 62" in the issue). The fix pairs a half-
  // unit tick interval with a one-decimal label, so no two ticks print
  // the same text.
  group('y-axis label resolution (#1445)', () {
    testWidgets(
      'a narrow kg range (62.0–62.8) shows one-decimal labels on half-kg ticks',
      (tester) async {
        WeightTrendChart.clock = () => DateTime(2026, 10, 22, 9);
        final start = DateTime(2026, 9, 23);
        final entries = [
          _entry(start, 62.0),
          _entry(start.add(const Duration(days: 7)), 62.3),
          _entry(start.add(const Duration(days: 14)), 62.5),
          _entry(start.add(const Duration(days: 21)), 62.8),
        ];

        final data = await _pumpChart(
          tester,
          entries: entries,
          windowDays: 30,
        );

        expect(data.titlesData.leftTitles.sideTitles.interval, 0.5);
        expect(_leftLabel(data, 62.0), '62.0');
        expect(_leftLabel(data, 62.5), '62.5');
        expect(_leftLabel(data, 63.0), '63.0');
      },
    );

    testWidgets(
      'a wide kg range (62–66) keeps whole-number labels on 1 kg ticks',
      (tester) async {
        WeightTrendChart.clock = () => DateTime(2026, 10, 22, 9);
        final start = DateTime(2026, 9, 23);
        final entries = [
          _entry(start, 62.0),
          _entry(start.add(const Duration(days: 7)), 63.5),
          _entry(start.add(const Duration(days: 14)), 65.1),
          _entry(start.add(const Duration(days: 21)), 66.0),
        ];

        final data = await _pumpChart(
          tester,
          entries: entries,
          windowDays: 30,
        );

        expect(data.titlesData.leftTitles.sideTitles.interval, 1.0);
        expect(_leftLabel(data, 62), '62');
        expect(_leftLabel(data, 66), '66');
      },
    );

    testWidgets(
      'the reported range (62–65.8) renders each whole kg once, with no '
      'endpoint label beside a tick',
      (tester) async {
        WeightTrendChart.clock = () => DateTime(2026, 10, 22, 9);
        final start = DateTime(2026, 9, 23);
        final entries = [
          _entry(start, 62.0),
          _entry(start.add(const Duration(days: 7)), 63.0),
          _entry(start.add(const Duration(days: 14)), 64.5),
          _entry(start.add(const Duration(days: 21)), 65.8),
        ];

        await _pumpChart(tester, entries: entries, windowDays: 30);

        // The axis pads to 61.43–66.37; before, both bounds got a label of
        // their own and the top one printed a second "66".
        expect(_renderedLeftLabels(tester).map((l) => l.$1), [
          '66',
          '65',
          '64',
          '63',
          '62',
        ]);
      },
    );

    testWidgets(
      'a wide kg range (80–100) steps the ticks to 5 kg so labels never '
      'overlap',
      (tester) async {
        WeightTrendChart.clock = () => DateTime(2026, 10, 22, 9);
        final start = DateTime(2026, 9, 23);
        final entries = [
          _entry(start, 80.0),
          _entry(start.add(const Duration(days: 7)), 86.0),
          _entry(start.add(const Duration(days: 14)), 93.0),
          _entry(start.add(const Duration(days: 21)), 100.0),
        ];

        final data = await _pumpChart(
          tester,
          entries: entries,
          windowDays: 30,
        );

        expect(data.titlesData.leftTitles.sideTitles.interval, 5.0);
        final labels = _renderedLeftLabels(tester);
        expect(labels.map((l) => l.$1), ['100', '95', '90', '85', '80']);
        for (var i = 1; i < labels.length; i++) {
          expect(
            labels[i].$2.top,
            greaterThanOrEqualTo(labels[i - 1].$2.bottom),
            reason: '"${labels[i].$1}" overlaps "${labels[i - 1].$1}"',
          );
        }
      },
    );

    testWidgets('identical weights render one label, on the weight itself', (
      tester,
    ) async {
      WeightTrendChart.clock = () => DateTime(2026, 10, 22, 9);
      final start = DateTime(2026, 9, 23);
      final entries = [
        _entry(start, 80.0),
        _entry(start.add(const Duration(days: 7)), 80.0),
      ];

      await _pumpChart(tester, entries: entries, windowDays: 30);

      // The axis pads to 79.5–80.5, both on the half-kg grid; dropping
      // the endpoint labels leaves the tick the line runs along.
      expect(_renderedLeftLabels(tester).map((l) => l.$1), ['80.0']);
    });
  });
}
