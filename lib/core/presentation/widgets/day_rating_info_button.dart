import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Info icon next to the streak or a coloured day total. One tap says which
/// days count and what that means for the day at hand (#1689).
class DayRatingInfoButton extends StatelessWidget {
  final String identifier;

  /// The day to explain, or null when it has no row.
  final TrackedDayEntity? trackedDay;

  /// Where the limits in the text come from while [trackedDay] is null: the
  /// latest loaded day that has a row.
  final TrackedDayEntity? latestTrackedDay;

  /// The date of the day to explain, and today's. A day that is not over yet
  /// can still change; the Diary also takes entries for days to come.
  final DateTime date;
  final DateTime today;

  /// Adds where to look up other days. For places that show no single day.
  final bool pointsToDiary;

  /// How rest days work, for the streak of a profile that uses them (#533).
  final String? restDaysNote;

  const DayRatingInfoButton({
    super.key,
    required this.identifier,
    required this.trackedDay,
    this.latestTrackedDay,
    required this.date,
    required this.today,
    this.pointsToDiary = false,
    this.restDaysNote,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      identifier: identifier,
      // Tight bounds, as for 'trends-log-weight'.
      container: true,
      child: IconButton(
        tooltip: S.of(context).dayRatingInfoTitle,
        icon: const Icon(Icons.info_outline_rounded, size: 22),
        color: Theme.of(context).brightness == Brightness.dark
            ? AppPalette.dark.textMuted
            : AppPalette.light.textMuted,
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => _DayRatingInfoDialog(this),
        ),
      ),
    );
  }
}

class _DayRatingInfoDialog extends StatelessWidget {
  final DayRatingInfoButton info;

  const _DayRatingInfoDialog(this.info);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final day = info.trackedDay;
    final isToday = DateUtils.isSameDay(info.date, info.today);
    final limits =
        (day ?? info.latestTrackedDay)?.kcalLimits ??
        TrackedDayEntity.defaultKcalLimits;
    const gap = SizedBox(height: Dimens.spacing12);

    return AlertDialog(
      icon: const Icon(Icons.info_outline_rounded),
      title: Text(s.dayRatingInfoTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isToday
                  ? s.dayRatingTodayLabel
                  : MaterialLocalizations.of(context).formatFullDate(info.date),
              style: text.titleSmall,
            ),
            Text(day == null ? s.nothingAddedLabel : _status(context, day)),
            if (CalendarDayCalc.daysBetween(info.today, info.date) >= 0)
              Text(s.dayRatingDayOpen),
            gap,
            Text(
              s.dayRatingInfoRule(
                EnergyDisplay.formatWithUnit(context, limits.under.toDouble()),
                EnergyDisplay.formatWithUnit(context, limits.over.toDouble()),
              ),
            ),
            gap,
            if (info.restDaysNote case final note?) ...[Text(note), gap],
            // The calendar's own dot colours: the first one follows the
            // accent the user picked, so naming a colour could be wrong.
            _legend(scheme.primary, s.dayRatingDotCounts),
            _legend(scheme.error, s.dayRatingDotDoesNotCount),
            if (info.pointsToDiary) ...[gap, Text(s.dayRatingDiaryHint)],
            gap,
            Text(s.dayRatingNeutralNote),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.dialogOKLabel),
        ),
      ],
    );
  }

  String _status(BuildContext context, TrackedDayEntity day) {
    final s = S.of(context);
    // A day without a goal is not rated (#1641).
    if (!day.hasGoal) {
      return day.hasConsumed ? s.diaryNoGoalForDayLabel : s.nothingAddedLabel;
    }

    // With a calorie goal under the lower limit a day without any calories is
    // within the limits, so the distance to the goal is not why it doesn't
    // count.
    if (day.isWithinKcalLimits && !day.isOnTrack) return s.nothingAddedLabel;

    final logged = EnergyDisplay.formatWithUnit(context, day.caloriesTracked);
    final goal = EnergyDisplay.formatWithUnit(context, day.calorieGoal);
    if (day.isOnTrack) return s.dayRatingCounts(logged, goal);

    // The gap between the two figures as shown, so that they add up.
    final gap =
        EnergyDisplay.displayValue(context, day.caloriesTracked) -
        EnergyDisplay.displayValue(context, day.calorieGoal);
    final difference = '${gap.abs()} ${EnergyDisplay.unitLabel(context)}';
    return gap > 0
        ? s.dayRatingAbove(logged, difference, goal)
        : s.dayRatingBelow(logged, difference, goal);
  }

  Widget _legend(Color color, String label) => Row(
    children: [
      Container(
        width: Dimens.spacing8,
        height: Dimens.spacing8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: Dimens.spacing8),
      Expanded(child: Text(label)),
    ],
  );
}
