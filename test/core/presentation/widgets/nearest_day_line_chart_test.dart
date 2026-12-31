import 'package:fl_chart/fl_chart.dart';
// The value a touch shows lives in the chart's render object only.
// ignore: implementation_imports
import 'package:fl_chart/src/chart/line_chart/line_chart_renderer.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/widgets/nearest_day_line_chart.dart';

// #1676. The drags over the real charts are in trends_chart_drag_test.dart.

Future<void> _pump(
  WidgetTester tester,
  List<List<FlSpot>> series, {
  double maxX = 6,
  BaseTouchCallback<LineTouchResponse>? touchCallback,
}) => tester.pumpWidget(
  MaterialApp(
    home: Center(
      child: SizedBox(
        width: 300,
        height: 140,
        child: NearestDayLineChart(
          LineChartData(
            minX: 0,
            maxX: maxX,
            minY: 0,
            maxY: 10,
            titlesData: const FlTitlesData(show: false),
            lineTouchData: LineTouchData(touchCallback: touchCallback),
            lineBarsData: [
              for (final spots in series) LineChartBarData(spots: spots),
            ],
          ),
        ),
      ),
    ),
  ),
);

/// The (day, value) pairs in the tooltip, top to bottom.
List<(double, double)> _shown(WidgetTester tester) => [
  for (final shown
      in tester
          .renderObject<RenderLineChart>(find.byType(LineChartLeaf))
          .data
          .showingTooltipIndicators)
    for (final spot in shown.showingSpots) (spot.x, spot.y),
];

Offset _at(WidgetTester tester, double fraction) {
  final rect = tester.getRect(find.byType(LineChartLeaf));
  return Offset(rect.left + rect.width * fraction, rect.center.dy);
}

void main() {
  testWidgets('a single day is shown wherever the finger is', (tester) async {
    await _pump(tester, [
      [const FlSpot(0, 4)],
    ], maxX: 0);
    final gesture = await tester.startGesture(_at(tester, 0.1));
    await tester.pump(const Duration(milliseconds: 600));
    for (final fraction in [0.1, 0.5, 0.9]) {
      await gesture.moveTo(_at(tester, fraction));
      await tester.pump();
      expect(_shown(tester), [(0, 4)]);
    }
    await gesture.up();
    await tester.pump();
    expect(_shown(tester), isEmpty);
  });

  for (final (name, series) in <(String, List<List<FlSpot>>)>[
    ('no series', []),
    ('a series without points', [[]]),
  ]) {
    testWidgets('$name: a drag shows nothing', (tester) async {
      await _pump(tester, series);
      final gesture = await tester.startGesture(_at(tester, 0.1));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(_at(tester, 0.9));
      await tester.pump();
      expect(_shown(tester), isEmpty);
      await gesture.up();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a series with no point on the shown day is left out', (
    tester,
  ) async {
    await _pump(tester, [
      [const FlSpot(0, 4), const FlSpot(6, 5)],
      [const FlSpot(6, 7)],
    ]);
    final gesture = await tester.startGesture(_at(tester, 0.2));
    await tester.pump(const Duration(milliseconds: 600));
    expect(_shown(tester), [(0, 4)]);

    await gesture.moveTo(_at(tester, 0.8));
    await tester.pump();
    expect(_shown(tester), [(6, 7), (6, 5)], reason: 'highest value on top');
    await gesture.up();
  });

  testWidgets('a hold the system takes away clears the value', (tester) async {
    await _pump(tester, [
      [const FlSpot(0, 4), const FlSpot(6, 5)],
    ]);
    final gesture = await tester.startGesture(_at(tester, 0.2));
    await tester.pump(const Duration(milliseconds: 600));
    expect(_shown(tester), isNotEmpty);
    await gesture.cancel();
    await tester.pump();
    expect(_shown(tester), isEmpty);
  });

  testWidgets('new data under the finger drops a day that is gone', (
    tester,
  ) async {
    await _pump(tester, [
      [const FlSpot(0, 4), const FlSpot(6, 5)],
    ]);
    final gesture = await tester.startGesture(_at(tester, 0.9));
    await tester.pump(const Duration(milliseconds: 600));
    expect(_shown(tester), [(6, 5)]);

    await _pump(tester, [
      [const FlSpot(0, 4)],
    ]);
    await tester.pumpAndSettle();
    expect(_shown(tester), isEmpty);
    expect(tester.takeException(), isNull);
    await gesture.up();
  });

  testWidgets('a touch callback on the data is still called', (tester) async {
    final events = <FlTouchEvent>[];
    await _pump(tester, [
      [const FlSpot(0, 4)],
    ], touchCallback: (event, _) => events.add(event));
    final gesture = await tester.startGesture(_at(tester, 0.2));
    await tester.pump(kLongPressTimeout);
    await gesture.up();
    expect(events.whereType<FlLongPressStart>(), hasLength(1));
    expect(events.whereType<FlLongPressEnd>(), hasLength(1));
  });
}
