import 'package:auto_size_text/auto_size_text.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/chart_touch.dart';
import 'package:opennutritracker/core/presentation/widgets/nearest_day_line_chart.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/features/trends/domain/entity/nutrient_day_entity.dart';
import 'package:opennutritracker/features/trends/domain/entity/trends_nutrient.dart';
import 'package:opennutritracker/features/trends/presentation/trends_overview_calc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The daily total of one nutrient, picked from a menu, over the Trends window
/// (#1507).
///
/// Three days that are easy to mix up look different: one without entries and
/// one whose foods have no value leave a gap in the line, a measured zero is a
/// point at 0. A total that misses a food's value has an open dot.
class NutrientTrendCard extends StatelessWidget {
  /// Longest window that marks every incomplete day. In a longer one the open
  /// dots would run into each other and hide the line.
  static const _maxDaysWithDots = 31;

  /// By [DayBoundaryCalc.dayKeyOf]; null when the entries could not be read.
  final Map<String, NutrientDayEntity>? nutrientDays;

  /// The nutrients to offer, at least one.
  final List<TrendsNutrient> nutrients;

  /// The one of [nutrients] to show, see [shownOf].
  final TrendsNutrient? picked;
  final ValueChanged<TrendsNutrient?> onPicked;
  final DateTime today; // the Diary's logical today (#139), the window's end
  final int windowDays;
  final AppPalette palette;

  const NutrientTrendCard({
    super.key,
    required this.nutrientDays,
    required this.nutrients,
    required this.picked,
    required this.onPicked,
    required this.today,
    required this.windowDays,
    required this.palette,
  });

  /// [picked], or the first of [nutrients] while nothing is picked or the
  /// settings hide the picked one.
  static TrendsNutrient shownOf(
    List<TrendsNutrient> nutrients,
    TrendsNutrient? picked,
  ) => nutrients.contains(picked) ? picked! : nutrients.first;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final text = Theme.of(context).textTheme;
    final nutrient = shownOf(nutrients, picked);

    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AutoSizeText(
            s.settingsNutrientsLabel,
            style: text.titleMedium,
            maxLines: 1,
            minFontSize: 12,
            overflow: TextOverflow.ellipsis,
          ),
          Semantics(
            identifier: 'trends-nutrient-picker',
            child: DropdownButton<TrendsNutrient>(
              value: nutrient,
              isExpanded: true,
              // As high as the text needs: large text can take two lines.
              itemHeight: null,
              items: [
                for (final n in nutrients)
                  DropdownMenuItem(value: n, child: Text(labelOf(s, n))),
              ],
              onChanged: onPicked,
            ),
          ),
          const SizedBox(height: Dimens.spacing16),
          ..._content(context, nutrient),
        ],
      ),
    );
  }

  List<Widget> _content(BuildContext context, TrendsNutrient nutrient) {
    final s = S.of(context);
    final muted = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: palette.textMuted);
    final nutrientDays = this.nutrientDays;
    if (nutrientDays == null) {
      return [Text(s.errorLoadingNutrients, style: muted)];
    }

    final (
      :window,
      :days,
      :totals,
      :loggedDays,
      :daysWithValue,
      :average,
    ) = nutrientWindow(
      nutrientDays,
      nutrient,
      today: today,
      windowDays: windowDays,
    );
    final incomplete = [
      for (final (i, day) in days.indexed)
        totals[i] != null && day!.isIncomplete(nutrient),
    ];
    if (loggedDays == 0) {
      return [Text(s.trendsPeriodNothingLogged, style: muted)];
    }
    if (average == null) {
      return [Text(s.trendsNutrientNoValue, style: muted)];
    }

    final incompleteDays = incomplete.where((i) => i).length;
    return [
      Semantics(
        label: labelOf(s, nutrient),
        child: SizedBox(
          height: 140,
          child: _chart(context, nutrient, window, totals, incomplete, average),
        ),
      ),
      const SizedBox(height: Dimens.spacing12),
      Text(
        s.trendsNutrientAverage(
          amountOf(average, nutrient),
          daysWithValue,
          loggedDays,
        ),
        style: muted,
      ),
      if (incompleteDays > 0) ...[
        const SizedBox(height: Dimens.spacing4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The open dot of these days in the chart above.
            if (windowDays <= _maxDaysWithDots) ...[
              Icon(
                Icons.radio_button_unchecked,
                size: 14,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: Dimens.spacing4),
            ],
            Expanded(
              child: Text(
                s.trendsNutrientIncomplete(incompleteDays),
                style: muted,
              ),
            ),
          ],
        ),
      ],
    ];
  }

  Widget _chart(
    BuildContext context,
    TrendsNutrient nutrient,
    List<DateTime> window,
    List<double?> totals,
    List<bool> incomplete,
    double average,
  ) {
    final s = S.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final dateFormat = DateFormat.MMMd(
      Localizations.localeOf(context).toLanguageTag(),
    );
    final highest = totals.nonNulls.reduce((a, b) => a > b ? a : b);

    bool hasDot(int i) {
      final alone =
          (i == 0 || totals[i - 1] == null) &&
          (i == totals.length - 1 || totals[i + 1] == null);
      // A day between two gaps has no line to show it.
      return alone ||
          totals.length <= 7 ||
          (incomplete[i] && totals.length <= _maxDaysWithDots);
    }

    String tooltip(int i) {
      final amount = amountOf(totals[i]!, nutrient);
      return '${dateFormat.format(window[i])}\n'
          '${incomplete[i] ? s.trendsNutrientAtLeast(amount) : amount}';
    }

    return NearestDayLineChart(
      LineChartData(
        minX: 0,
        maxX: (totals.length - 1).toDouble(),
        minY: 0,
        // Not a fixed margin: a vitamin's totals can be below 1.
        maxY: highest > 0 ? highest * 1.15 : 1,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: const FlTitlesData(show: false),
        lineTouchData: labelledTouch(
          context,
          (spot) => tooltip(spot.x.toInt()),
        ),
        // The average named below the chart, which gives the line its scale.
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            HorizontalLine(
              y: average,
              color: palette.textMuted,
              strokeWidth: 1.2,
              dashArray: const [6, 4],
            ),
          ],
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (final (i, total) in totals.indexed)
                total == null ? FlSpot.nullSpot : FlSpot(i.toDouble(), total),
            ],
            isCurved: true,
            preventCurveOverShooting: true,
            color: accent,
            barWidth: 3,
            dotData: FlDotData(
              checkToShowDot: (spot, _) => hasDot(spot.x.toInt()),
              getDotPainter: (spot, _, _, _) => FlDotCirclePainter(
                radius: 3.5,
                color: incomplete[spot.x.toInt()] ? palette.surface : accent,
                strokeColor: accent,
                strokeWidth: 2,
              ),
            ),
            belowBarData: BarAreaData(
              show: true,
              color: accent.withValues(alpha: 0.12),
            ),
          ),
        ],
      ),
    );
  }

  /// With the decimals the Diary's nutrient panel uses.
  static String amountOf(double value, TrendsNutrient nutrient) =>
      '${value.toStringAsFixed(value >= 10 ? 0 : 1)} ${nutrient.unit}';

  static String labelOf(S s, TrendsNutrient nutrient) => switch (nutrient) {
    TrendsNutrient.carbs => s.carbsLabel,
    TrendsNutrient.fat => s.fatLabel,
    TrendsNutrient.protein => s.proteinLabel,
    TrendsNutrient.fiber => s.fiberLabel,
    TrendsNutrient.sugar => s.sugarLabel,
    TrendsNutrient.saturatedFat => s.saturatedFatLabel,
    TrendsNutrient.monounsaturatedFat => s.monounsaturatedFatLabel,
    TrendsNutrient.polyunsaturatedFat => s.polyunsaturatedFatLabel,
    TrendsNutrient.transFat => s.transFatLabel,
    TrendsNutrient.cholesterol => s.cholesterolLabel,
    TrendsNutrient.sodium => s.sodiumLabel,
    TrendsNutrient.potassium => s.potassiumLabel,
    TrendsNutrient.calcium => s.calciumLabel,
    TrendsNutrient.magnesium => s.magnesiumLabel,
    TrendsNutrient.iron => s.ironLabel,
    TrendsNutrient.zinc => s.zincLabel,
    TrendsNutrient.phosphorus => s.phosphorusLabel,
    TrendsNutrient.vitaminA => s.vitaminALabel,
    TrendsNutrient.vitaminC => s.vitaminCLabel,
    TrendsNutrient.vitaminD => s.vitaminDLabel,
    TrendsNutrient.vitaminB6 => s.vitaminB6Label,
    TrendsNutrient.vitaminB12 => s.vitaminB12Label,
    TrendsNutrient.niacin => s.niacinLabel,
    TrendsNutrient.thiamin => s.thiaminLabel,
    TrendsNutrient.riboflavin => s.riboflavinLabel,
    TrendsNutrient.pantothenicAcid => s.pantothenicAcidLabel,
    TrendsNutrient.folateTotal => s.folateTotalLabel,
    TrendsNutrient.vitaminE => s.vitaminELabel,
    TrendsNutrient.vitaminK => s.vitaminKLabel,
    TrendsNutrient.copper => s.copperLabel,
    TrendsNutrient.manganese => s.manganeseLabel,
    TrendsNutrient.selenium => s.seleniumLabel,
  };
}
