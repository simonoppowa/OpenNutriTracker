import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The body fat line on the history screen and the Trends page (#1287).
///
/// Shows the [windowDays] calendar days that end today, like the weight
/// chart. It draws the readings, the user's own target if they set one, and
/// nothing else: no average and no range that would rate them.
class BodyFatTrendChart extends StatelessWidget {
  final List<BodyFatLogEntity> entries;
  final int windowDays;

  /// The percentage the user typed in as their target, or null for none.
  final double? target;

  static const double _height = 220;

  const BodyFatTrendChart({
    super.key,
    required this.entries,
    required this.windowDays,
    this.target,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Built from calendar fields, not `subtract(Duration)`, so a clock change
    // inside the window cannot shift its start (#1207).
    final windowStart = DateTime(
      today.year,
      today.month,
      today.day - (windowDays - 1),
    );
    final past = entries.where((e) => !e.day.isAfter(today));
    final inWindow = past.where((e) => !e.day.isBefore(windowStart)).toList()
      ..sort((a, b) => a.day.compareTo(b.day));

    if (inWindow.length < 2) {
      return SizedBox(
        height: _height,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              // Older readings may exist: asking for more would then read as
              // if they were lost.
              past.length < 2
                  ? S.of(context).weightHistoryChartEmptyState
                  : S.of(context).bodyFatChartRangeEmptyState,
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
    final target = this.target;
    // The axis reaches to the target, however far off it is. The weight
    // chart leaves a far target out, but there the axis could grow without
    // end; a percentage keeps it within the limits of the log.
    final values = [for (final entry in inWindow) entry.percent, ?target];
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
    ].firstWhere((step) => (maxY - minY) / step <= 7, orElse: () => 20.0);
    // Readings can be years apart, where a day and month alone are ambiguous.
    final dateFormat = windowDays > 365
        ? DateFormat.yMMM(localeTag)
        : DateFormat.MMMd(localeTag);
    final color = theme.colorScheme.primary;
    const hidden = AxisTitles(sideTitles: SideTitles(showTitles: false));

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 24, 16),
      child: Semantics(
        label: S.of(context).bodyFatLabel,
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
                        formatBodyFatPercent(spot.y, localeTag),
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
                    // Shrinks at a large font, which would cut off the "%".
                    getTitlesWidget: (value, meta) => FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        formatBodyFatPercent(value, localeTag),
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
                    // Today's label would be cut off at the card's edge.
                    maxIncluded: false,
                    getTitlesWidget: (value, meta) => Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        dateFormat.format(
                          DateUtils.addDaysToDate(windowStart, value.toInt()),
                        ),
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                  ),
                ),
              ),
              extraLinesData: ExtraLinesData(
                horizontalLines: [
                  if (target != null)
                    HorizontalLine(
                      y: target,
                      color: theme.colorScheme.outline,
                      strokeWidth: 1.2,
                      dashArray: const [6, 4],
                    ),
                ],
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: [
                    for (final entry in inWindow)
                      FlSpot(
                        CalendarDayCalc.daysBetween(
                          windowStart,
                          entry.day,
                        ).toDouble(),
                        entry.percent,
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
