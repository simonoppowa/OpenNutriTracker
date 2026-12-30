import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// A line through one measured value per day, first used for the waist log
/// (#1629).
///
/// Shows the [windowDays] calendar days that end today, like the weight
/// chart. It draws the measurements and nothing else: no target, no average
/// and no range that would rate them.
class MeasurementTrendChart extends StatelessWidget {
  /// The values in the unit they are shown in, in any order.
  final List<(DateTime day, double value)> points;
  final int windowDays;

  /// Formats a value for the axis and for the tooltip.
  final String Function(double value) formatAxis;
  final String Function(double value) formatTooltip;

  /// Names the chart to a screen reader.
  final String semanticLabel;

  static const double _height = 220;

  const MeasurementTrendChart({
    super.key,
    required this.points,
    required this.windowDays,
    required this.formatAxis,
    required this.formatTooltip,
    required this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = DateUtils.dateOnly(DateTime.now());
    // Built from calendar fields, not `subtract(Duration)`, so a clock change
    // inside the window cannot shift its start (#1207).
    final windowStart = CalendarDayCalc.addDays(today, -(windowDays - 1));
    final past = points.where((p) => !p.$1.isAfter(today));
    final inWindow = past.where((p) => !p.$1.isBefore(windowStart)).toList()
      ..sort((a, b) => a.$1.compareTo(b.$1));

    if (inWindow.length < 2) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _height),
        child: Center(
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              // Older measurements may exist: asking for more would then read
              // as if they were lost (#1749).
              past.length < 2
                  ? S.of(context).weightHistoryChartEmptyState
                  : S.of(context).weightHistoryChartRangeEmptyState,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final values = inWindow.map((p) => p.$2);
    final lowest = values.reduce(min);
    final highest = values.reduce(max);
    // A flat line still needs a range, or fl_chart throws.
    final padding = ((highest - lowest) * 0.15).clamp(0.5, 5.0);
    final minY = max(0.0, lowest - padding);
    final maxY = highest + padding;
    // At most seven labels, on values that one decimal prints exactly.
    final yInterval = const [
      0.5,
      1.0,
      2.0,
      5.0,
      10.0,
      20.0,
    ].firstWhere((step) => (maxY - minY) / step <= 7, orElse: () => 50.0);
    // Measurements can be years apart, where a day and month are ambiguous.
    final dateFormat = windowDays > 365
        ? DateFormat.yMMM(localeTag)
        : DateFormat.MMMd(localeTag);
    final color = theme.colorScheme.primary;
    const hidden = AxisTitles(sideTitles: SideTitles(showTitles: false));

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 24, 16),
      child: Semantics(
        label: semanticLabel,
        child: SizedBox(
          height: _height,
          child: LineChart(
            LineChartData(
              minX: 0,
              maxX: (windowDays - 1).toDouble(),
              minY: minY,
              maxY: maxY,
              gridData: const FlGridData(show: false),
              borderData: FlBorderData(show: false),
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (_) => theme.colorScheme.inverseSurface,
                  getTooltipItems: (spots) => [
                    for (final spot in spots)
                      LineTooltipItem(
                        formatTooltip(spot.y),
                        TextStyle(color: theme.colorScheme.onInverseSurface),
                      ),
                  ],
                ),
              ),
              titlesData: FlTitlesData(
                topTitles: hidden,
                rightTitles: hidden,
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 48,
                    interval: yInterval,
                    // The padded bounds are off the grid of labels.
                    minIncluded: false,
                    maxIncluded: false,
                    // Shrinks at a large font, which would cut it off.
                    getTitlesWidget: (value, meta) => FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        formatAxis(value),
                        maxLines: 1,
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 28,
                    interval: max(1, windowDays / 5).ceilToDouble(),
                    // Today's label would be cut off at the edge.
                    maxIncluded: false,
                    getTitlesWidget: (value, meta) => Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        dateFormat.format(
                          CalendarDayCalc.addDays(windowStart, value.toInt()),
                        ),
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                  ),
                ),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: [
                    for (final (day, value) in inWindow)
                      FlSpot(
                        CalendarDayCalc.daysBetween(
                          windowStart,
                          day,
                        ).toDouble(),
                        value,
                      ),
                  ],
                  isCurved: true,
                  preventCurveOverShooting: true,
                  color: color,
                  barWidth: 2.5,
                  dotData: FlDotData(
                    getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                      radius: 3,
                      color: color,
                      strokeWidth: 0,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
