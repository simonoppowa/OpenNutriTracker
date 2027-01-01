import 'dart:math';

import 'package:auto_size_text/auto_size_text.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/chart_touch.dart';
import 'package:opennutritracker/core/presentation/widgets/nearest_day_line_chart.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/widgets/custom_tracker_icon_display.dart';
import 'package:opennutritracker/features/trends/presentation/trends_overview_calc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// How often one custom tracker, picked from a menu, was logged on each day of
/// the Trends window (#1304).
///
/// It counts and concludes nothing (#1081): no goal, average or direction, and
/// one colour whatever the count. A day without an entry is a gap that is
/// called "nothing logged", never a 0.
class CustomTrackerTrendCard extends StatelessWidget {
  /// The longest window a screen reader is read day by day.
  static const _maxDaysReadOut = 7;

  /// At least one.
  final List<CustomTrackerCountsEntity> trackers;

  /// The id of the one of [trackers] to show, see [shownOf].
  final String? pickedId;
  final ValueChanged<String?> onPicked;
  final DateTime today; // the Diary's logical today (#139), the window's end
  final int windowDays;
  final AppPalette palette;

  const CustomTrackerTrendCard({
    super.key,
    required this.trackers,
    required this.pickedId,
    required this.onPicked,
    required this.today,
    required this.windowDays,
    required this.palette,
  });

  /// The one with [pickedId], or the first of [trackers] while nothing is
  /// picked or the picked one is deleted.
  static CustomTrackerCountsEntity shownOf(
    List<CustomTrackerCountsEntity> trackers,
    String? pickedId,
  ) =>
      trackers.where((t) => t.tracker.id == pickedId).firstOrNull ??
      trackers.first;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final shown = shownOf(trackers, pickedId);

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
              value: shown.tracker.id,
              isExpanded: true,
              // As high as the text needs: large text can take two lines.
              itemHeight: null,
              items: [
                for (final CustomTrackerCountsEntity(:tracker) in trackers)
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
              onChanged: onPicked,
            ),
          ),
          const SizedBox(height: Dimens.spacing16),
          ..._content(context, shown),
        ],
      ),
    );
  }

  List<Widget> _content(BuildContext context, CustomTrackerCountsEntity shown) {
    final s = S.of(context);
    final muted = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: palette.textMuted);
    final (:window, :counts, :loggedDays, total: _, :most) = trackerWindow(
      shown.countByDay,
      today: today,
      windowDays: windowDays,
    );
    if (loggedDays == 0) {
      return [Text(s.customTrackerPeriodEmptyLabel, style: muted)];
    }

    return [
      Semantics(
        // Of its own, or the days are read out as part of the card's title.
        container: true,
        label: [
          shown.tracker.name,
          if (window.length <= _maxDaysReadOut)
            for (final (i, day) in window.indexed)
              _dayText(context, day, counts[i]),
        ].join('\n'),
        child: SizedBox(
          height: 140,
          child: _chart(context, window, counts, most),
        ),
      ),
      const SizedBox(height: Dimens.spacing12),
      Text(
        s.customTrackerChartSummary(loggedDays, window.length, most),
        style: muted,
      ),
      if (loggedDays < window.length) ...[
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
  Widget _chart(
    BuildContext context,
    List<DateTime> window,
    List<int> counts,
    int most,
  ) {
    final accent = Theme.of(context).colorScheme.primary;
    final touch = labelledTouch(
      context,
      (spot) =>
          _dayText(context, window[spot.x.toInt()], counts[spot.x.toInt()]),
    );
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
          lineTouchData: touch.copyWith(
            // A dot on the baseline would read as a 0.
            getTouchedSpotIndicator: (bar, indexes) => [
              for (final i in indexes)
                counts[i] == 0
                    ? null
                    : touch.getTouchedSpotIndicator(bar, [i]).single,
            ],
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
              // A gradient and no colour, so that the touched dot is not
              // invisible as well.
              gradient: const LinearGradient(colors: [nothing, nothing]),
              barWidth: 0,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: nothing,
                spotsLine: BarAreaSpotsLine(
                  show: true,
                  checkToShowSpotLine: (spot) => spot.y > 0,
                  flLineStyle: FlLine(
                    color: accent,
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

  String _dayText(BuildContext context, DateTime day, int count) {
    final s = S.of(context);
    final date = DateFormat.MMMEd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(day);
    final entries = count == 0
        ? s.customTrackerNothingLoggedLabel
        : s.customTrackerEntryCountLabel(count);
    return '$date: $entries';
  }
}
