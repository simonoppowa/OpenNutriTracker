import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/trends_chart.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/features/trends/domain/entity/trends_nutrient.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_overview_calc.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/body_fat_card.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/custom_tracker_trend_card.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/nutrient_trend_card.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/period_balance_card.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/trends_loaded_builder.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/trends_range_pills.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/trends_tile.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The Trends tab: the streak, the range pills, then a tile per metric with
/// its headline for the range, in the user's chart order (#531). A tile opens
/// its metric's page, which shows that metric's card.
class TrendsOverview extends StatelessWidget {
  final TrendsLoaded state;

  /// Null while calories and macros are hidden (#1312).
  final Widget? streak;
  final ValueNotifier<TrendsNutrient?> pickedNutrient;

  /// The picked custom tracker's id, which a rename keeps.
  final ValueNotifier<String?> pickedTrackerId;
  final TrendsCardBuilder caloriesCard;
  final TrendsCardBuilder macrosCard;
  final TrendsCardBuilder waterCard;
  final TrendsCardBuilder weightCard;

  const TrendsOverview({
    super.key,
    required this.state,
    required this.streak,
    required this.pickedNutrient,
    required this.pickedTrackerId,
    required this.caloriesCard,
    required this.macrosCard,
    required this.waterCard,
    required this.weightCard,
  });

  /// Narrowest room for a tile's figures in a two-column row, before scaling
  /// for the text size. Below it the tiles take a row each.
  static const double _minTileContentWidth = 110;

  @override
  Widget build(BuildContext context) {
    final streak = this.streak;
    final tiles = _tiles(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final half =
            (constraints.maxWidth - 2 * Dimens.spacing16 - Dimens.spacing12) /
            2;
        final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final oneColumn =
            half - 2 * Dimens.spacing16 < _minTileContentWidth * textScale;
        return ListView(
          padding: const EdgeInsets.fromLTRB(
            Dimens.spacing16,
            Dimens.spacing8,
            Dimens.spacing16,
            Dimens.spacing32,
          ),
          children: [
            if (streak != null) ...[
              streak,
              const SizedBox(height: Dimens.spacing16),
            ],
            TrendsRangePills(rangeDays: state.rangeDays),
            const SizedBox(height: Dimens.spacing16),
            for (var i = 0; i < tiles.length; i += oneColumn ? 1 : 2)
              Padding(
                padding: const EdgeInsets.only(bottom: Dimens.spacing12),
                child: oneColumn || i + 1 == tiles.length
                    ? tiles[i]
                    // One height for both tiles of a row.
                    : IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: tiles[i]),
                            const SizedBox(width: Dimens.spacing12),
                            Expanded(child: tiles[i + 1]),
                          ],
                        ),
                      ),
              ),
          ],
        );
      },
    );
  }

  List<Widget> _tiles(BuildContext context) {
    final s = S.of(context);
    final nutrients = _offeredNutrients(context, state);
    return [
      for (final chart in state.chartOrder)
        ...switch (chart) {
          // Keeps its place in the order while hidden.
          TrendsChart.calories => [
            if (showsEnergyAndMacros(context))
              TrendsTile(
                id: 'trends-tile-calories',
                title: s.trendsCaloriesLabel,
                page: _caloriesPage,
                child: _CaloriesHeadline(state: state),
              ),
          ],
          TrendsChart.macros => [
            TrendsTile(
              id: 'trends-tile-macros',
              title: s.trendsMacrosLabel,
              page: macrosCard,
              child: _MacrosHeadline(state: state),
            ),
            // The nutrients have no place of their own in the order (#1507):
            // they follow the macros and move with them.
            if (nutrients.isNotEmpty)
              TrendsTile(
                id: 'trends-tile-nutrients',
                title: s.settingsNutrientsLabel,
                page: _nutrientsPage,
                child: ValueListenableBuilder(
                  valueListenable: pickedNutrient,
                  builder: (context, picked, _) => _NutrientHeadline(
                    state: state,
                    nutrient: NutrientTrendCard.shownOf(nutrients, picked),
                  ),
                ),
              ),
          ],
          TrendsChart.water => [
            TrendsTile(
              id: 'trends-tile-water',
              title: s.trendsWaterLabel,
              page: waterCard,
              child: _WaterHeadline(state: state),
            ),
          ],
          TrendsChart.weight => [
            TrendsTile(
              id: 'trends-tile-weight',
              title: s.weightHistoryWeightLabel,
              page: weightCard,
              child: _WeightHeadline(state: state),
            ),
          ],
        },
      // Not in the order yet: it shows only once there is an entry (#1287).
      if (state.bodyFat.isNotEmpty)
        TrendsTile(
          id: 'trends-tile-body-fat',
          title: s.bodyFatLabel,
          page: (context, state, palette) => BodyFatCard(
            entries: state.bodyFat,
            rangeDays: state.weightWindowDays,
          ),
          child: _BodyFatHeadline(state: state),
        ),
      // Not in the order either: the setting that sorts the tiles would name
      // it to people who never switched the trackers on (#1304).
      if (state.customTrackers.isNotEmpty)
        TrendsTile(
          id: 'trends-tile-custom-trackers',
          title: s.customTrackersLabel,
          page: _customTrackersPage,
          child: ValueListenableBuilder(
            valueListenable: pickedTrackerId,
            builder: (context, pickedId, _) => _CustomTrackerHeadline(
              state: state,
              shown: CustomTrackerTrendCard.shownOf(
                state.customTrackers,
                pickedId,
              ),
            ),
          ),
        ),
    ];
  }

  Widget _caloriesPage(
    BuildContext context,
    TrendsLoaded state,
    AppPalette palette,
  ) {
    // The setting can only change behind an open page, but then it holds
    // here too.
    if (!showsEnergyAndMacros(context)) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CaloriesStats(state: state, palette: palette),
        const SizedBox(height: Dimens.spacing16),
        // The period's sums (#1507) lead the chart.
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
        caloriesCard(context, state, palette),
      ],
    );
  }

  Widget _nutrientsPage(
    BuildContext context,
    TrendsLoaded state,
    AppPalette palette,
  ) {
    final nutrients = _offeredNutrients(context, state);
    if (nutrients.isEmpty) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: pickedNutrient,
      builder: (context, picked, _) => NutrientTrendCard(
        nutrientDays: state.nutrientDays,
        nutrients: nutrients,
        picked: picked,
        onPicked: (nutrient) => pickedNutrient.value = nutrient,
        today: state.logicalToday,
        windowDays: state.windowDays,
        palette: palette,
      ),
    );
  }

  Widget _customTrackersPage(
    BuildContext context,
    TrendsLoaded state,
    AppPalette palette,
  ) {
    // The last one can go behind an open page, with a profile switch.
    if (state.customTrackers.isEmpty) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: pickedTrackerId,
      builder: (context, pickedId, _) => CustomTrackerTrendCard(
        trackers: state.customTrackers,
        pickedId: pickedId,
        onPicked: (id) => pickedTrackerId.value = id,
        today: state.logicalToday,
        windowDays: state.windowDays,
        palette: palette,
      ),
    );
  }

  static List<TrendsNutrient> _offeredNutrients(
    BuildContext context,
    TrendsLoaded state,
  ) {
    final showEnergyAndMacros = showsEnergyAndMacros(context);
    return [
      for (final nutrient in state.nutrients)
        if (showEnergyAndMacros ||
            (nutrient != TrendsNutrient.carbs &&
                nutrient != TrendsNutrient.fat))
          nutrient,
    ];
  }
}

double _averageKcal(TrendsLoaded state) =>
    windowAverage(state.days.map((d) => d.caloriesTracked), state.windowDays);

/// The calories tile's average a day, over the average goal when there is one.
class _CaloriesHeadline extends StatelessWidget {
  final TrendsLoaded state;

  const _CaloriesHeadline({required this.state});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final goal = averageCalorieGoal(state.days);
    final unit = EnergyDisplay.unitLabel(context);
    final value = EnergyDisplay.formatValue(context, _averageKcal(state));
    return TrendsTileValue(
      value: goal == null
          ? '$value $unit'
          : '$value / ${EnergyDisplay.formatValue(context, goal)} $unit',
      caption: state.days.any((d) => d.caloriesTracked > 0)
          ? s.trendsDailyAverageLabel
          : s.trendsNoCaloriesInRange,
    );
  }
}

/// The calories page's figures over its chart: the average a day and the
/// average goal, as the tile shows them.
class _CaloriesStats extends StatelessWidget {
  final TrendsLoaded state;
  final AppPalette palette;

  const _CaloriesStats({required this.state, required this.palette});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final text = Theme.of(context).textTheme;
    final goal = averageCalorieGoal(state.days);
    final rows = [
      (
        s.trendsDailyAverageLabel,
        EnergyDisplay.formatWithUnit(context, _averageKcal(state)),
      ),
      if (goal != null)
        (s.goalLabel, EnergyDisplay.formatWithUnit(context, goal)),
    ];
    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, value) in rows)
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Dimens.spacing4),
                // One line where both fit, else the value goes below.
                child: OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      label,
                      style: text.bodyMedium?.copyWith(
                        color: palette.textMuted,
                      ),
                    ),
                    Text(
                      value,
                      style: text.titleMedium?.copyWith(
                        color: palette.textStrong,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The macros tile's grams a day of carbs, fat and protein, averaged and
/// rounded as the Daily average card shows them.
class _MacrosHeadline extends StatelessWidget {
  final TrendsLoaded state;

  const _MacrosHeadline({required this.state});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final text = Theme.of(context).textTheme;
    double average(double? Function(TrackedDayEntity d) of) =>
        windowAverage(state.days.map(of), state.windowDays);
    final rows = [
      if (showsEnergyAndMacros(context)) ...[
        (s.carbsLabel, average((d) => d.carbsTracked)),
        (s.fatLabel, average((d) => d.fatTracked)),
      ],
      (s.proteinLabel, average((d) => d.proteinTracked)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (label, grams) in rows)
          MergeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: text.labelMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: Dimens.spacing8),
                Text(
                  '${grams.round()} ${s.gramUnit}',
                  style: text.bodySmall?.copyWith(
                    color: palette.textStrong,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        Text(
          s.trendsDailyAverageLabel,
          style: text.bodySmall?.copyWith(color: palette.textMuted),
        ),
      ],
    );
  }
}

/// The nutrients tile's picked nutrient. Its average is over the days with a
/// value, not over the whole window as on the macros tile, so it says how
/// many those are.
class _NutrientHeadline extends StatelessWidget {
  final TrendsLoaded state;
  final TrendsNutrient nutrient;

  const _NutrientHeadline({required this.state, required this.nutrient});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final nutrientDays = state.nutrientDays;
    final totals = nutrientDays == null
        ? null
        : nutrientWindow(
            nutrientDays,
            nutrient,
            today: state.logicalToday,
            windowDays: state.windowDays,
          );
    final average = totals?.average;
    return TrendsTileValue(
      label: NutrientTrendCard.labelOf(s, nutrient),
      value: average == null
          ? '–'
          : NutrientTrendCard.amountOf(average, nutrient),
      caption: totals == null
          ? s.errorLoadingNutrients
          : totals.loggedDays == 0
          ? s.trendsPeriodNothingLogged
          : average == null
          ? s.trendsNutrientNoValue
          : s.trendsPeriodBasedOnDays(totals.daysWithValue),
    );
  }
}

/// The custom trackers tile's picked tracker: its entries in the range, and on
/// how many days. Without an entry it shows a dash, not a 0 (#1304).
class _CustomTrackerHeadline extends StatelessWidget {
  final TrendsLoaded state;
  final CustomTrackerCountsEntity shown;

  const _CustomTrackerHeadline({required this.state, required this.shown});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final (:window, counts: _, :loggedDays, :total, :most) = trackerWindow(
      shown.countByDay,
      today: state.logicalToday,
      windowDays: state.windowDays,
    );
    return TrendsTileValue(
      label: shown.tracker.name,
      value: loggedDays == 0 ? '–' : s.customTrackerEntryCountLabel(total),
      caption: loggedDays == 0
          ? s.customTrackerPeriodEmptyLabel
          : s.customTrackerChartSummary(loggedDays, window.length, most),
    );
  }
}

/// The last of [readings], which are sorted oldest first, that is not after
/// today. Readings are dated by the wall clock, and their charts end on it.
T? _latest<T>(List<T> readings, DateTime Function(T) dateOf) {
  final today = DayBoundaryCalc.currentLogicalDayMinutes(0);
  return readings.where((r) => !dateOf(r).isAfter(today)).lastOrNull;
}

/// The date under a latest reading. The range does not change that reading,
/// which can be older than the range.
String _readingDate(BuildContext context, DateTime date) => DateFormat.yMMMd(
  Localizations.localeOf(context).toLanguageTag(),
).format(date);

/// The weight tile's latest weigh-in, in the user's body-weight unit.
class _WeightHeadline extends StatelessWidget {
  final TrendsLoaded state;

  const _WeightHeadline({required this.state});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final latest = _latest(state.weight, (entry) => entry.date);
    return TrendsTileValue(
      value: latest == null
          ? '–'
          : formatBodyWeight(
              latest.weightKg,
              state.bodyWeightUnit,
              kgLabel: s.kgLabel,
              lbLabel: s.lbsLabel,
              stLabel: s.stLabel,
            ),
      caption: latest == null ? null : _readingDate(context, latest.date),
    );
  }
}

/// The body fat tile's latest reading.
class _BodyFatHeadline extends StatelessWidget {
  final TrendsLoaded state;

  const _BodyFatHeadline({required this.state});

  @override
  Widget build(BuildContext context) {
    final latest = _latest(
      state.bodyFat.sortedBy((entry) => entry.day),
      (entry) => entry.day,
    );
    return TrendsTileValue(
      value: latest == null
          ? '–'
          : formatBodyFatPercent(
              latest.percent,
              Localizations.localeOf(context).toLanguageTag(),
            ),
      caption: latest == null ? null : _readingDate(context, latest.day),
    );
  }
}

/// The water tile's average a day over the goal, in ml or fl oz as the water
/// card's header shows it (#1306).
class _WaterHeadline extends StatelessWidget {
  final TrendsLoaded state;

  const _WaterHeadline({required this.state});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final (:averageMl, :loggedDays) = waterAverage(
      state.waterByDay,
      state.logicalToday,
      state.windowDays,
    );
    final goalMl = state.waterGoalMl;
    return TrendsTileValue(
      value: state.usesImperialFoodUnits
          ? s.waterChipLabelFlOz(
              UnitCalc.mlToFlOz(averageMl.toDouble()).round(),
              UnitCalc.mlToFlOz(goalMl.toDouble()).round(),
            )
          : s.waterChipLabel(averageMl, goalMl),
      caption: loggedDays > 0
          ? s.trendsDailyAverageLabel
          : s.trendsNoWaterInRange,
    );
  }
}
