import 'package:auto_size_text/auto_size_text.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/trends_chart.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/chart_touch.dart';
import 'package:opennutritracker/core/presentation/widgets/day_rating_info_button.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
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
import 'package:opennutritracker/features/trends/presentation/widgets/body_fat_card.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/nutrient_trend_card.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/period_balance_card.dart';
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

  @override
  void initState() {
    super.initState();
    _trendsBloc.add(const LoadTrendsEvent());
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<TrendsBloc>.value(
      value: _trendsBloc,
      child: const _TrendsView(),
    );
  }
}

class _TrendsView extends StatelessWidget {
  const _TrendsView();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return BlocBuilder<TrendsBloc, TrendsState>(
      // A reload keeps the loaded page until its result is in: a spinner in
      // between would flash and lose the scroll position on every resume.
      buildWhen: (previous, current) =>
          !(previous is TrendsLoaded && current is TrendsLoading),
      builder: (context, state) {
        // A failed reload also replaces the charts: they could be old, for
        // another range, or another profile's.
        if (state is TrendsFailed) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(Dimens.spacing16),
            child: Center(
              child: ErrorDialog(
                errorText: S.of(context).errorLoadingTrends,
                // Refresh, not Load: it keeps the range the user picked.
                onRefreshPressed: () =>
                    context.read<TrendsBloc>().add(const RefreshTrendsEvent()),
                retryIdentifier: 'trends-retry',
              ),
            ),
          );
        }
        if (state is! TrendsLoaded) {
          return const Center(child: CircularProgressIndicator());
        }
        // Never one profile's charts under another's name.
        if (context.read<TrendsBloc>().isOfPreviousProfile) {
          return const Center(child: CircularProgressIndicator());
        }
        final showEnergyAndMacros = showsEnergyAndMacros(context);
        final nutrients = [
          for (final nutrient in state.nutrients)
            if (showEnergyAndMacros ||
                (nutrient != TrendsNutrient.carbs &&
                    nutrient != TrendsNutrient.fat))
              nutrient,
        ];
        return ListView(
          padding: EdgeInsets.fromLTRB(
            Dimens.spacing16,
            Dimens.spacing8,
            Dimens.spacing16,
            Dimens.spacing32 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            // The streak counts days on track with the calorie goal.
            if (showEnergyAndMacros) ...[
              _StreakCard(
                days: state.days,
                today: state.logicalToday,
                priorWeek: state.priorWeek,
                daysBeforeWindow: state.daysBeforeWindow,
                palette: palette,
              ),
              const SizedBox(height: Dimens.spacing16),
            ],
            _RangeSelector(rangeDays: state.rangeDays),
            // The calories chart keeps its place in the order while hidden.
            for (final chart in state.chartOrder.where(
              (chart) => showEnergyAndMacros || chart != TrendsChart.calories,
            )) ...[
              const SizedBox(height: Dimens.spacing16),
              // The period's sums (#1507) have no place of their own in the
              // order: they lead the calories chart and move with it.
              if (chart == TrendsChart.calories)
                if (state.loggedDays case final loggedDays?) ...[
                  PeriodBalanceCard(
                    days: state.days,
                    loggedDays: loggedDays,
                    windowDays: state.windowDays,
                    today: state.logicalToday,
                    palette: palette,
                  ),
                  const SizedBox(height: Dimens.spacing16),
                ],
              switch (chart) {
                TrendsChart.calories => _CaloriesTrendCard(
                  days: state.days,
                  today: state.logicalToday,
                  rangeDays: state.windowDays,
                  palette: palette,
                ),
                TrendsChart.macros => _MacrosTrendCard(
                  days: state.days,
                  rangeDays: state.windowDays,
                  palette: palette,
                ),
                TrendsChart.water => _WaterTrendCard(
                  waterByDay: state.waterByDay,
                  today: state.logicalToday,
                  goalMl: state.waterGoalMl,
                  rangeDays: state.windowDays,
                  palette: palette,
                  usesImperialUnits: state.usesImperialFoodUnits,
                ),
                TrendsChart.weight => _WeightCard(
                  entries: state.weight,
                  bodyWeightUnit: state.bodyWeightUnit,
                  targetWeightKg: state.targetWeightKg,
                  rangeDays: state.weightWindowDays,
                  palette: palette,
                  // 0 is the "All" chip, already the longest range.
                  onShowAll: state.rangeDays == 0
                      ? null
                      : () => context.read<TrendsBloc>().add(
                          const LoadTrendsEvent(rangeDays: 0),
                        ),
                ),
              },
              // Like the sums, the nutrients have no place of their own: they
              // follow the macros and move with them.
              if (chart == TrendsChart.macros && nutrients.isNotEmpty) ...[
                const SizedBox(height: Dimens.spacing16),
                NutrientTrendCard(
                  nutrientDays: state.nutrientDays,
                  nutrients: nutrients,
                  today: state.logicalToday,
                  windowDays: state.windowDays,
                  palette: palette,
                ),
              ],
            ],
            // Not in the order yet: it shows only once there is an entry.
            if (state.bodyFat.isNotEmpty) ...[
              const SizedBox(height: Dimens.spacing16),
              BodyFatCard(
                entries: state.bodyFat,
                rangeDays: state.weightWindowDays,
              ),
            ],
          ],
        );
      },
    );
  }
}

class _RangeSelector extends StatelessWidget {
  final int rangeDays;
  const _RangeSelector({required this.rangeDays});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        identifier: 'trends-range-selector',
        child: SegmentedButton<int>(
          showSelectedIcon: false,
          segments: [
            const ButtonSegment(value: 7, label: Text('7d')),
            const ButtonSegment(value: 30, label: Text('30d')),
            const ButtonSegment(value: 90, label: Text('90d')),
            // 0 is the "All" sentinel; the bloc resolves it to the full span.
            ButtonSegment(value: 0, label: Text(S.of(context).allItemsLabel)),
          ],
          selected: {rangeDays},
          onSelectionChanged: (s) => context
              .read<TrendsBloc>()
              .add(LoadTrendsEvent(rangeDays: s.first)),
        ),
      ),
    );
  }
}

/// Whether no day of [days] that counts anything eaten lacks a goal (#1641).
/// A row without a goal and without food, as a failed import leaves behind,
/// has nothing to rate.
bool _allEatenDaysHaveGoals(List<TrackedDayEntity> days) =>
    days.every((d) => d.hasGoal || !d.hasConsumed);

class _StreakCard extends StatelessWidget {
  final List<TrackedDayEntity> days;
  // The Diary's logical today (#139), which the streak and week run to.
  final DateTime today;
  final List<TrackedDayEntity> priorWeek;
  final List<TrackedDayEntity> daysBeforeWindow;
  final AppPalette palette;
  const _StreakCard({
    required this.days,
    required this.today,
    required this.priorWeek,
    required this.daysBeforeWindow,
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
    final streakDays = <DateTime>{
      ...onTrackDays,
      for (final d in daysBeforeWindow)
        if (onTrack(d)) DateTime(d.day.year, d.day.month, d.day.day),
    };
    final firstDay = streakDays.fold(today, (a, b) => b.isBefore(a) ? b : a);
    final stats = streakStats(streakDays, firstDay, today);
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
    final goals = <double>[];
    // The goal line spans the whole window, so it would also rate days in it
    // that have no goal (#1641).
    final allHaveGoals = _allEatenDaysHaveGoals(days);
    // One key per calendar day: a 24-hour step skips a day across a
    // spring-forward (#1224).
    final windowDays = CalendarDayCalc.daysEnding(today, rangeDays);
    var loggedDays = 0;
    for (int i = 0; i < rangeDays; i++) {
      final d = byDay[windowDays[i]];
      final tracked = d?.caloriesTracked ?? 0;
      if (tracked > 0) loggedDays++;
      spots.add(FlSpot(i.toDouble(), EnergyDisplay.convert(context, tracked)));
      if (d != null && allHaveGoals && d.hasGoal) {
        goals.add(EnergyDisplay.convert(context, d.calorieGoal));
      }
    }
    final avgGoal = goals.isEmpty ? 0.0 : goals.reduce((a, b) => a + b) / goals.length;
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
    var sum = 0;
    var loggedDays = 0;
    // One key per calendar day, as on the calorie card (#1224).
    final windowDays = CalendarDayCalc.daysEnding(today, rangeDays);
    for (int i = 0; i < rangeDays; i++) {
      final ml = waterByDay[windowDays[i]] ?? 0;
      spots.add(FlSpot(i.toDouble(), _toUnit(ml)));
      if (ml > 0) {
        sum += ml;
        loggedDays++;
      }
    }
    final avgMl = loggedDays == 0 ? 0 : (sum / rangeDays).round();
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
  double _avg(Iterable<double?> values) {
    final present = values.whereType<double>().toList();
    if (present.isEmpty) return 0;
    return present.reduce((a, b) => a + b) / rangeDays;
  }

  /// The goal averaged over the days that have one. A day without a
  /// tracked-day row has no goal rather than a goal of zero, so dividing
  /// by the range showed a week with one day logged a seventh of the goal.
  /// A stored goal of zero, which an import can bring in, counts as none
  /// too, as on the calorie card.
  double _avgGoal(Iterable<double?> values) {
    final present = values.whereType<double>().where((g) => g > 0).toList();
    if (present.isEmpty) return 0;
    return present.reduce((a, b) => a + b) / present.length;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // The intake covers every day of the window. With eaten days in it that
    // have no goal (#1641) the goals cover fewer days than the intake, and
    // comparing the two would rate the days without one.
    final allHaveGoals = _allEatenDaysHaveGoals(days);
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
