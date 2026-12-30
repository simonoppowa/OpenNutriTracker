import 'dart:math';

import 'package:auto_size_text/auto_size_text.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/nearest_day_line_chart.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/widgets/custom_tracker_icon_display.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// How often one custom tracker, picked from a menu, was logged on each day of
/// the Trends window (#1304).
///
/// It counts and concludes nothing (#1081): no goal, average or direction, and
/// one colour whatever the count. A day without an entry is a gap that is
/// called "nothing logged", never a 0.
class CustomTrackerTrendCard extends StatefulWidget {
  /// At least one.
  final List<CustomTrackerCountsEntity> trackers;
  final DateTime today; // the Diary's logical today (#139), the window's end
  final int windowDays;
  final AppPalette palette;

  const CustomTrackerTrendCard({
    super.key,
    required this.trackers,
    required this.today,
    required this.windowDays,
    required this.palette,
  });

  @override
  State<CustomTrackerTrendCard> createState() => _CustomTrackerTrendCardState();
}

class _CustomTrackerTrendCardState extends State<CustomTrackerTrendCard>
    with AutomaticKeepAliveClientMixin {
  /// The longest window a screen reader is read day by day.
  static const _maxDaysReadOut = 7;

  /// The picked tracker's id, which a rename keeps.
  String? _pickedId;

  // The page's list drops a card that is scrolled away, and the pick with it.
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final text = Theme.of(context).textTheme;
    // The picked one can be deleted while the page is open.
    final picked =
        widget.trackers.where((t) => t.tracker.id == _pickedId).firstOrNull ??
        widget.trackers.first;

    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AutoSizeText(
            S.of(context).customTrackersLabel,
            style: text.titleMedium,
            maxLines: 1,
            minFontSize: 12,
            overflow: TextOverflow.ellipsis,
          ),
          Semantics(
            identifier: 'trends-custom-tracker-picker',
            child: DropdownButton<String>(
              value: picked.tracker.id,
              isExpanded: true,
              // As high as the text needs: large text can take two lines.
              itemHeight: null,
              items: [
                for (final CustomTrackerCountsEntity(:tracker)
                    in widget.trackers)
                  DropdownMenuItem(
                    value: tracker.id,
                    child: Row(
                      children: [
                        Icon(tracker.icon.iconData, size: 20),
                        const SizedBox(width: Dimens.spacing8),
                        Expanded(
                          child: Text(
                            tracker.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              onChanged: (id) => setState(() => _pickedId = id),
            ),
          ),
          const SizedBox(height: Dimens.spacing16),
          ..._content(context, picked),
        ],
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    CustomTrackerCountsEntity picked,
  ) {
    final s = S.of(context);
    final muted = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: widget.palette.textMuted);
    // One key per calendar day, as on the calorie card (#1224).
    final window = CalendarDayCalc.daysEnding(widget.today, widget.windowDays);
    final counts = [
      for (final day in window)
        picked.countByDay[DayBoundaryCalc.dayKeyOf(day, 0)] ?? 0,
    ];
    final logged = counts.where((count) => count > 0);
    if (logged.isEmpty) {
      return [Text(s.customTrackerPeriodEmptyLabel, style: muted)];
    }
    final most = logged.reduce(max);

    return [
      Semantics(
        // Of its own, or the days are read out as part of the card's title.
        container: true,
        label: [
          picked.tracker.name,
          if (window.length <= _maxDaysReadOut)
            for (final (i, day) in window.indexed) _dayText(s, day, counts[i]),
        ].join('\n'),
        child: SizedBox(height: 140, child: _chart(window, counts, most)),
      ),
      const SizedBox(height: Dimens.spacing12),
      Text(
        s.customTrackerChartSummary(logged.length, window.length, most),
        style: muted,
      ),
      if (logged.length < window.length) ...[
        const SizedBox(height: Dimens.spacing4),
        Text(s.customTrackerChartGapNote, style: muted),
      ],
    ];
  }

  /// One bar per day with an entry.
  ///
  /// Drawn as the lines below the points of an invisible line, so that a touch
  /// picks the nearest day as on the other charts, also where a bar is a
  /// pixel wide.
  Widget _chart(List<DateTime> window, List<int> counts, int most) {
    final s = S.of(context);
    final colors = Theme.of(context).colorScheme;
    const nothing = Colors.transparent;

    return LayoutBuilder(
      builder: (context, constraints) => NearestDayLineChart(
        LineChartData(
          // Half a day more on either side, for the width of the outer bars.
          minX: -0.5,
          maxX: window.length - 0.5,
          minY: 0,
          maxY: most * 1.15,
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: const FlTitlesData(show: false),
          lineTouchData: LineTouchData(
            getTouchedSpotIndicator: (_, indexes) => [
              for (final _ in indexes)
                const TouchedSpotIndicatorData(
                  FlLine(color: nothing),
                  FlDotData(show: false),
                ),
            ],
            touchTooltipData: LineTouchTooltipData(
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipColor: (_) => colors.inverseSurface,
              getTooltipItems: (spots) => [
                for (final spot in spots)
                  LineTooltipItem(
                    _dayText(s, window[spot.x.toInt()], counts[spot.x.toInt()]),
                    TextStyle(color: colors.onInverseSurface),
                  ),
              ],
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [
                for (final (i, count) in counts.indexed)
                  FlSpot(
                    i.toDouble(),
                    // Beside a very high day a low one would have no visible
                    // bar and pass for a day without an entry.
                    count == 0 ? 0 : max(count.toDouble(), most * 0.03),
                  ),
              ],
              color: nothing,
              barWidth: 0,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: nothing,
                spotsLine: BarAreaSpotsLine(
                  show: true,
                  checkToShowSpotLine: (spot) => spot.y > 0,
                  flLineStyle: FlLine(
                    color: colors.primary,
                    strokeWidth: (constraints.maxWidth / window.length * 0.6)
                        .clamp(1, 24),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _dayText(S s, DateTime day, int count) {
    final date = DateFormat.MMMEd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(day);
    final entries = count == 0
        ? s.customTrackerNothingLoggedLabel
        : s.customTrackerEntryCountLabel(count);
    return '$date: $entries';
  }
}
