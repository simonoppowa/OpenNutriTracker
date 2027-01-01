import 'package:auto_size_text/auto_size_text.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/chart_touch.dart';
import 'package:opennutritracker/core/presentation/widgets/day_rating_info_button.dart';
import 'package:opennutritracker/core/presentation/widgets/nearest_day_line_chart.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/weight_trend_chart.dart';
import 'package:opennutritracker/features/trends/domain/entity/trends_nutrient.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/log_weight.dart';
import 'package:opennutritracker/features/trends/presentation/trends_calc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_overview_calc.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/trends_loaded_builder.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/trends_overview.dart';
import 'package:opennutritracker/generated/l10n.dart';

class TrendsPage extends StatefulWidget {
  const TrendsPage({super.key});

  @override
  State<TrendsPage> createState() => _TrendsPageState();
}

class _TrendsPageState extends State<TrendsPage> {
  // The bloc is a GetIt singleton, so provide it by value rather than letting
  // BlocProvider close it on dispose. Settings holds the same instance and
  // pokes it with LoadTrendsEvent when the body-weight unit changes.
  final TrendsBloc _trendsBloc = locator<TrendsBloc>();
  final _pickedNutrient = ValueNotifier<TrendsNutrient?>(null);

  @override
  void initState() {
    super.initState();
    _trendsBloc.add(const LoadTrendsEvent());
  }

  @override
  void dispose() {
    _pickedNutrient.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<TrendsBloc>.value(
      value: _trendsBloc,
      child: _TrendsView(pickedNutrient: _pickedNutrient),
    );
  }
}

class _TrendsView extends StatelessWidget {
  /// The nutrient picked on the nutrients page. It lives as long as the tab,
  /// so the tile follows the pick and the page opens on it again.
  final ValueNotifier<TrendsNutrient?> pickedNutrient;

  const _TrendsView({required this.pickedNutrient});

  @override
  Widget build(BuildContext context) {
    return TrendsLoadedBuilder(
      builder: (context, state, palette) => TrendsOverview(
        state: state,
        pickedNutrient: pickedNutrient,
        // The streak counts days on track with the calorie goal.
        streak: showsEnergyAndMacros(context)
            ? _StreakCard(
                days: state.days,
                today: state.logicalToday,
                priorWeek: state.priorWeek,
                daysBeforeWindow: state.daysBeforeWindow,
                restDays: state.streakRestDays,
                palette: palette,
              )
            : null,
        caloriesCard: (context, state, palette) => _CaloriesTrendCard(
          days: state.days,
          today: state.logicalToday,
          rangeDays: state.windowDays,
          palette: palette,
        ),
        macrosCard: (context, state, palette) => _MacrosTrendCard(
          days: state.days,
          rangeDays: state.windowDays,
          palette: palette,
        ),
        waterCard: (context, state, palette) => _WaterTrendCard(
          waterByDay: state.waterByDay,
          today: state.logicalToday,
          goalMl: state.waterGoalMl,
          rangeDays: state.windowDays,
          palette: palette,
          usesImperialUnits: state.usesImperialFoodUnits,
        ),
        weightCard: (context, state, palette) => _WeightCard(
          entries: state.weight,
          bodyWeightUnit: state.bodyWeightUnit,
          targetWeightKg: state.targetWeightKg,
          rangeDays: state.weightWindowDays,
          palette: palette,
          // 0 is the "All" pill, already the longest range.
          onShowAll: state.rangeDays == 0
              ? null
              : () => context.read<TrendsBloc>().add(
                  const LoadTrendsEvent(rangeDays: 0),
                ),
        ),
      ),
    );
  }
}

class _StreakCard extends StatelessWidget {
  final List<TrackedDayEntity> days;
  // The Diary's logical today (#139), which the streak and week run to.
  final DateTime today;
  final List<TrackedDayEntity> priorWeek;
  final List<TrackedDayEntity> daysBeforeWindow;
  final bool restDays;
  final AppPalette palette;
  const _StreakCard({
    required this.days,
    required this.today,
    required this.priorWeek,
    required this.daysBeforeWindow,
    required this.restDays,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final text = Theme.of(context).textTheme;
    final weekEnd = today;
    // Calendar days: a `Duration` lands an hour off midnight across a DST
    // transition and can pull an eighth day into the week (#1224).
    final weekStart = CalendarDayCalc.addDays(weekEnd, -6);

    bool onTrack(TrackedDayEntity d) => d.isOnTrack;

    final onTrackDays = <DateTime>{
      for (final d in days)
        if (onTrack(d)) DateTime(d.day.year, d.day.month, d.day.day),
    };
    // The whole history, not the picked range: a streak is as long as it is,
    // and so is the best one.
    final stats = StreakHistory(
      [...daysBeforeWindow, ...days],
      restDays: restDays,
    ).on(today);
    final streakColor = stats.todayOpen ? palette.textMuted : accent;

    // Week-over-week on-track delta (this week vs the prior week).
    // Suppress the chip when the prior week is empty — a new user with
    // no baseline would otherwise see a large green delta against 0.
    final priorOnTrack = priorWeek.where(onTrack).toList();
    final thisWeek = onTrackDays
        .where((day) =>
            !day.isBefore(weekStart) && !day.isAfter(weekEnd))
        .length;
    final delta = priorOnTrack.isNotEmpty
        ? thisWeek - priorOnTrack.length
        : 0;

    final comparison = [
      if (delta != 0) ...[
        _WeekDeltaChip(delta: delta, palette: palette),
        const SizedBox(height: 6),
      ],
      Text(
        '${S.of(context).trendsBestStreakLabel} ${stats.longest}',
        style: text.bodySmall?.copyWith(color: palette.textMuted),
      ),
    ];
    // At a large font a second column leaves the streak no room, so the
    // comparison goes below it.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 13;

    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(Dimens.spacing12),
            decoration: BoxDecoration(
                color: streakColor.withValues(alpha: 0.16),
                shape: BoxShape.circle),
            child: Icon(Icons.local_fire_department_rounded,
                color: streakColor, size: 28),
          ),
          const SizedBox(width: Dimens.spacing16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${stats.current}',
                    style: text.headlineSmall?.copyWith(
                        color: stats.todayOpen ? palette.textMuted : null)),
                Text(S.of(context).trendsDayStreakLabel,
                    // The grey alone says nothing to a screen reader.
                    semanticsLabel: stats.todayOpen
                        ? '${S.of(context).trendsDayStreakLabel}, '
                            '${S.of(context).trendsStreakTodayOpenLabel}'
                        : null,
                    style: text.bodyMedium?.copyWith(color: palette.textMuted)),
                if (restDays)
                  Text(
                    S.of(context).trendsRestDaysSavedLabel(stats.restDaysSaved),
                    style: text.bodySmall?.copyWith(color: palette.textMuted),
                  ),
                // By its date: a rest day is not one of the days counted. With
                // the year, as it can be long ago in a long streak.
                if (stats.lastRestDay case final restDay?)
                  Text(
                    S
                        .of(context)
                        .trendsLastRestDayLabel(
                          MaterialLocalizations.of(
                            context,
                          ).formatShortDate(restDay),
                        ),
                    style: text.bodySmall?.copyWith(color: palette.textMuted),
                  ),
                if (stacked) ...[
                  const SizedBox(height: Dimens.spacing8),
                  ...comparison,
                ],
              ],
            ),
          ),
          if (!stacked)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: comparison,
            ),
          DayRatingInfoButton(
            identifier: 'trends-streak-info',
            trackedDay: days
                .where((d) => DateUtils.isSameDay(d.day, today))
                .firstOrNull,
            latestTrackedDay: days.isEmpty
                ? null
                : days.reduce((a, b) => a.day.isAfter(b.day) ? a : b),
            date: today,
            today: today,
            pointsToDiary: true,
            restDaysNote: restDays
                ? S
                      .of(context)
                      .dayRatingRestDays(streakDaysPerRestDay, maxSavedRestDays)
                : null,
          ),
        ],
      ),
    );
  }
}

/// Week-over-week change in on-track days, shown as a coloured arrow + number
/// (locale-neutral — no wording needed).
class _WeekDeltaChip extends StatelessWidget {
  final int delta;
  final AppPalette palette;
  const _WeekDeltaChip({required this.delta, required this.palette});

  @override
  Widget build(BuildContext context) {
    final up = delta > 0;
    final color = up ? palette.proteinColor : palette.fatColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: Dimens.borderRadiusS,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, color: color, size: 16),
          const SizedBox(width: 2),
          Text('${delta.abs()}',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
        ],
      ),
    );
  }
}

class _CaloriesTrendCard extends StatelessWidget {
  final List<TrackedDayEntity> days;
  final DateTime today; // the Diary's logical today (#139), the window's end
  final int rangeDays;
  final AppPalette palette;
  const _CaloriesTrendCard({
    required this.days,
    required this.today,
    required this.rangeDays,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final accent = Theme.of(context).colorScheme.primary;
    final byDay = {for (final d in days) DateTime(d.day.year, d.day.month, d.day.day): d};
    // Full per-day series across the window; missing days contribute 0 tracked.
    // Values are converted to the user's energy unit up front (#1362), so the
    // plotted line, the goal reference and the tooltip all read in kcal or kJ.
    final spots = <FlSpot>[];
    // One key per calendar day: a 24-hour step skips a day across a
    // spring-forward (#1224).
    final windowDays = CalendarDayCalc.daysEnding(today, rangeDays);
    var loggedDays = 0;
    for (int i = 0; i < rangeDays; i++) {
      final d = byDay[windowDays[i]];
      final tracked = d?.caloriesTracked ?? 0;
      if (tracked > 0) loggedDays++;
      spots.add(FlSpot(i.toDouble(), EnergyDisplay.convert(context, tracked)));
    }
    final avgGoal =
        EnergyDisplay.convert(context, averageCalorieGoal(days) ?? 0);
    final maxTracked = spots.fold<double>(0, (m, s) => s.y > m ? s.y : m);
    final maxY = [maxTracked, avgGoal].reduce((a, b) => a > b ? a : b) * 1.15 + 1;
    final unit = EnergyDisplay.unitLabel(context);
    final dateFormat =
        DateFormat.MMMd(Localizations.localeOf(context).toLanguageTag());

    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(S.of(context).trendsCaloriesLabel, style: text.titleMedium),
          const SizedBox(height: Dimens.spacing20),
          // A range with nothing logged says so, rather than drawing a flat
          // line along the bottom.
          if (loggedDays == 0)
            _NoDataInRange(S.of(context).trendsNoCaloriesInRange)
          else
            Semantics(
              label: S.of(context).trendsCaloriesLabel,
              child: SizedBox(
                height: 140,
                child: NearestDayLineChart(
                  LineChartData(
                    minX: 0,
                    maxX: (rangeDays - 1).toDouble(),
                    minY: 0,
                    maxY: maxY,
                    gridData: const FlGridData(show: false),
                    borderData: FlBorderData(show: false),
                    titlesData: const FlTitlesData(show: false),
                    lineTouchData: labelledTouch(
                      context,
                      (s) => s.y.toInt().toString(),
                      after: (s) =>
                          ' $unit\n${dateFormat.format(windowDays[s.x.round()])}',
                    ),
                    // Dashed average-goal reference: the line above/below it
                    // reads as days over / under goal at a glance.
                    extraLinesData: avgGoal <= 0
                        ? const ExtraLinesData()
                        : ExtraLinesData(horizontalLines: [
                            HorizontalLine(
                              y: avgGoal,
                              color: palette.textMuted,
                              strokeWidth: 1.2,
                              dashArray: const [6, 4],
                            ),
                          ]),
                    lineBarsData: [
                      LineChartBarData(
                        spots: spots,
                        isCurved: true,
                        preventCurveOverShooting: true,
                        color: accent,
                        barWidth: 3,
                        dotData: FlDotData(show: rangeDays <= 7),
                        belowBarData: BarAreaData(
                            show: true, color: accent.withValues(alpha: 0.12)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _WaterTrendCard extends StatelessWidget {
  final Map<DateTime, int> waterByDay;
  final DateTime today; // the Diary's logical today (#139), the window's end
  final int goalMl;
  final int rangeDays;
  final AppPalette palette;
  final bool usesImperialUnits;
  const _WaterTrendCard({
    required this.waterByDay,
    required this.today,
    required this.goalMl,
    required this.rangeDays,
    required this.palette,
    this.usesImperialUnits = false,
  });

  // #1306: plot, label and tooltip in fl oz with imperial food units, the way
  // the calorie card follows the energy unit (#1362).
  double _toUnit(num ml) =>
      usesImperialUnits ? UnitCalc.mlToFlOz(ml.toDouble()) : ml.toDouble();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final color = palette.proteinColor;
    final spots = <FlSpot>[];
    // One key per calendar day, as on the calorie card (#1224).
    final windowDays = CalendarDayCalc.daysEnding(today, rangeDays);
    for (int i = 0; i < rangeDays; i++) {
      final ml = waterByDay[windowDays[i]] ?? 0;
      spots.add(FlSpot(i.toDouble(), _toUnit(ml)));
    }
    final (averageMl: avgMl, :loggedDays) =
        waterAverage(waterByDay, today, rangeDays);
    final goal = _toUnit(goalMl);
    // From a little under the period's lowest day to a little over its
    // highest (or the goal), so the days' differences fill the chart.
    final range = fittedRange([
      for (final s in spots) s.y,
      if (goalMl > 0) goal,
    ], minSpan: _toUnit(100));
    final unit =
        usesImperialUnits ? S.of(context).flOzUnit : S.of(context).mlLabel;
    final dateFormat =
        DateFormat.MMMd(Localizations.localeOf(context).toLanguageTag());

    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // One line where both fit, else the amount goes below the title.
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            children: [
              AutoSizeText(S.of(context).trendsWaterLabel,
                  style: text.titleMedium,
                  maxLines: 1,
                  minFontSize: 12,
                  overflow: TextOverflow.ellipsis),
              Text(
                usesImperialUnits
                    ? S.of(context).waterChipLabelFlOz(
                        _toUnit(avgMl).round(), goal.round())
                    : S.of(context).waterChipLabel(avgMl, goalMl),
                style: text.bodySmall?.copyWith(
                    color: palette.textMuted, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: Dimens.spacing20),
          if (loggedDays == 0)
            _NoDataInRange(S.of(context).trendsNoWaterInRange)
          else
            Semantics(
              label: S.of(context).trendsWaterLabel,
              child: SizedBox(
                height: 140,
                child: NearestDayLineChart(
                  LineChartData(
                    minX: 0,
                    maxX: (rangeDays - 1).toDouble(),
                    minY: range.min,
                    maxY: range.max,
                    gridData: const FlGridData(show: false),
                    borderData: FlBorderData(show: false),
                    titlesData: const FlTitlesData(show: false),
                    lineTouchData: labelledTouch(
                      context,
                      (s) => s.y.round().toString(),
                      after: (s) =>
                          ' $unit\n${dateFormat.format(windowDays[s.x.round()])}',
                    ),
                    extraLinesData: goalMl <= 0
                        ? const ExtraLinesData()
                        : ExtraLinesData(horizontalLines: [
                            HorizontalLine(
                              y: goal,
                              color: palette.textMuted,
                              strokeWidth: 1.2,
                              dashArray: const [6, 4],
                            ),
                          ]),
                    lineBarsData: [
                      LineChartBarData(
                        spots: spots,
                        isCurved: true,
                        preventCurveOverShooting: true,
                        color: color,
                        barWidth: 3,
                        // A dot a day up to a month, so each day's total
                        // reads as its own point on the 30-day range too.
                        dotData: FlDotData(show: rangeDays <= 31),
                        belowBarData: BarAreaData(
                            show: true, color: color.withValues(alpha: 0.12)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MacrosTrendCard extends StatelessWidget {
  final List<TrackedDayEntity> days;
  final AppPalette palette;
  final int rangeDays;
  const _MacrosTrendCard({
    required this.days,
    required this.palette,
    required this.rangeDays,
  });

  /// The day's intake averaged over every day of the range.
  double _avg(Iterable<double?> values) => windowAverage(values, rangeDays);

  /// The goal averaged over the days that have one.
  double _avgGoal(Iterable<double?> values) => averageGoal(values) ?? 0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // The intake covers every day of the window. With eaten days in it that
    // have no goal (#1641) the goals cover fewer days than the intake, and
    // comparing the two would rate the days without one.
    final allHaveGoals = allEatenDaysHaveGoals(days);
    final goalDays = allHaveGoals
        ? days.where((d) => d.hasGoal)
        : const <TrackedDayEntity>[];
    final rows = [
      if (showsEnergyAndMacros(context)) ...[
        (S.of(context).carbsLabel, _avg(days.map((d) => d.carbsTracked)),
            _avgGoal(goalDays.map((d) => d.carbsGoal)), palette.carbs),
        (S.of(context).fatLabel, _avg(days.map((d) => d.fatTracked)),
            _avgGoal(goalDays.map((d) => d.fatGoal)), palette.fat),
      ],
      (S.of(context).proteinLabel, _avg(days.map((d) => d.proteinTracked)),
          _avgGoal(goalDays.map((d) => d.proteinGoal)), palette.protein),
    ];
    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Average intake vs goal over the window — daily-average macros.
          Text(S.of(context).trendsDailyAverageLabel, style: text.titleMedium),
          const SizedBox(height: Dimens.spacing16),
          for (final (label, intake, goal, color) in rows) ...[
            Row(
              children: [
                Expanded(
                  child: Text(label,
                      style: text.labelMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
                const SizedBox(width: Dimens.spacing8),
                // Rounded, not cut off: 438.9 g reads 439 g.
                Text(
                    allHaveGoals
                        ? '${intake.round()} / ${goal.round()} g'
                        : '${intake.round()} g',
                    style: text.bodySmall?.copyWith(color: palette.textStrong, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: goal <= 0 ? 0 : (intake / goal).clamp(0.0, 1.0),
                minHeight: 8,
                backgroundColor: palette.surfaceMuted,
                valueColor: AlwaysStoppedAnimation(color),
              ),
            ),
            const SizedBox(height: Dimens.spacing16),
          ],
        ],
      ),
    );
  }
}

/// Stands in for a chart whose range has nothing logged, at the chart's
/// height so the card keeps its size.
class _NoDataInRange extends StatelessWidget {
  final String message;
  const _NoDataInRange(this.message);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 140,
      child: Center(
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ),
    );
  }
}

class _WeightCard extends StatelessWidget {
  final List<WeightLogEntity> entries;
  final BodyWeightUnit bodyWeightUnit;
  final double? targetWeightKg;
  final int rangeDays;
  final AppPalette palette;
  final VoidCallback? onShowAll;
  const _WeightCard({
    required this.entries,
    required this.bodyWeightUnit,
    required this.targetWeightKg,
    required this.rangeDays,
    required this.palette,
    required this.onShowAll,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final projection = weightProjection(
      [for (final e in entries) (date: e.date, kg: e.weightKg)],
      targetWeightKg,
    );
    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AutoSizeText(S.of(context).weightHistoryWeightLabel,
                    style: text.titleMedium,
                    maxLines: 1,
                    minFontSize: 12,
                    overflow: TextOverflow.ellipsis),
              ),
              Semantics(
                identifier: 'trends-log-weight',
                // Tight bounds: without this the node inherits the whole
                // card's box (the container gotcha) and coordinate taps miss.
                container: true,
                child: IconButton(
                  tooltip: S.of(context).weightHistoryAddEntry,
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () =>
                      logWeightFromTrends(context, bodyWeightUnit),
                ),
              ),
            ],
          ),
          if (projection != null)
            Text(
              _projectionLabel(context, projection),
              style: text.bodySmall?.copyWith(color: palette.textMuted),
            ),
          const SizedBox(height: Dimens.spacing12),
          WeightTrendChart(
            entries: entries,
            bodyWeightUnit: bodyWeightUnit,
            targetWeightKg: targetWeightKg,
            windowDays: rangeDays,
            onShowAll: onShowAll,
          ),
        ],
      ),
    );
  }

  /// One-line weight outlook: the weekly rate of change (in the user's unit),
  /// plus a rough number of weeks to the target when one is set and the trend
  /// is heading toward it.
  String _projectionLabel(
    BuildContext context,
    ({double ratePerWeek, int? weeksToTarget}) projection,
  ) {
    final String rateStr;
    switch (bodyWeightUnit) {
      case BodyWeightUnit.kg:
        final rate = projection.ratePerWeek;
        final sign = rate >= 0 ? '+' : '';
        rateStr = '$sign${rate.toStringAsFixed(1)} ${S.of(context).kgLabel}';
      case BodyWeightUnit.lb:
        final rate = projection.ratePerWeek * 2.20462;
        final sign = rate >= 0 ? '+' : '';
        rateStr = '$sign${rate.toStringAsFixed(1)} ${S.of(context).lbsLabel}';
      case BodyWeightUnit.st:
        // Decimal stones for rate display.
        final rate = projection.ratePerWeek * 2.20462 / 14;
        final sign = rate >= 0 ? '+' : '';
        rateStr = '$sign${rate.toStringAsFixed(2)} ${S.of(context).stLabel}';
    }
    var label = '$rateStr${S.of(context).trendsPerWeekSuffix}';
    if (projection.weeksToTarget != null) {
      label += ' · ~${projection.weeksToTarget} '
          '${S.of(context).trendsWeeksToGoalLabel}';
    }
    return label;
  }
}
