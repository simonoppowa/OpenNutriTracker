import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

/// A [LineChart] that keeps the nearest day's value up for as long as a
/// finger is on it, one x unit being one day (#1676).
///
/// fl_chart's own handling drops the value in three places a drag passes
/// through: more than 10 px from a point, while its tap recogniser has given
/// up but its pan has not started, and it looks up each series on its own, so
/// a series without a point on the day shows another day's value beside it.
/// Here the touch picks one day and every series shows that day or nothing.
class NearestDayLineChart extends StatefulWidget {
  final LineChartData data;

  const NearestDayLineChart(this.data, {super.key});

  @override
  State<NearestDayLineChart> createState() => _NearestDayLineChartState();
}

class _NearestDayLineChartState extends State<NearestDayLineChart> {
  double? _touchedX;

  /// New data animates in, a touch does not: animated, each snap would lag a
  /// frame behind the finger.
  bool _animate = true;

  @override
  void didUpdateWidget(NearestDayLineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    _animate = true;
  }

  void _onTouch(FlTouchEvent event, LineTouchResponse? response) {
    widget.data.lineTouchData.touchCallback?.call(event, response);
    // Not the end of the touch: the pan or long press that outlives the tap
    // reports its own end, also when a scroll takes the finger over.
    if (event is FlTapCancelEvent) return;
    // Sorted by distance, so the first is on the nearest day.
    final nearest = response?.lineBarSpots?.firstOrNull;
    _show(event.isInterestedForInteractions ? nearest?.x : null);
  }

  void _show(double? x) {
    if (!mounted || x == _touchedX) return;
    setState(() {
      _touchedX = x;
      _animate = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final bars = <LineChartBarData>[];
    final shown = <LineBarSpot>[];
    for (final (barIndex, bar) in data.lineBarsData.indexed) {
      final index = bar.spots.indexWhere((s) => s.x == _touchedX);
      bars.add(bar.copyWith(showingIndicators: [if (index >= 0) index]));
      if (index >= 0) shown.add(LineBarSpot(bar, barIndex, bar.spots[index]));
    }
    // Highest value on top, the order fl_chart lists them in.
    shown.sort((a, b) => b.y.compareTo(a.y));

    return Listener(
      // A long press the system cancels ends without an event from fl_chart.
      onPointerCancel: (_) => _show(null),
      child: LineChart(
        data.copyWith(
          lineBarsData: bars,
          showingTooltipIndicators: [
            if (shown.isNotEmpty) ShowingTooltipIndicators(shown),
          ],
          lineTouchData: data.lineTouchData.copyWith(
            handleBuiltInTouches: false,
            touchSpotThreshold: double.infinity,
            touchCallback: _onTouch,
          ),
        ),
        duration: _animate ? const Duration(milliseconds: 150) : Duration.zero,
      ),
    );
  }
}
