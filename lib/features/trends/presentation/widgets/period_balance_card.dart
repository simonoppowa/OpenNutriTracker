import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/logged_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/features/trends/presentation/period_balance_calc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Everything eaten over the Trends window against the sum of those days' own
/// goals (#1507). A day of heavy activity raises its goal along with its
/// intake, so it no longer reads as eating too much.
class PeriodBalanceCard extends StatelessWidget {
  final List<TrackedDayEntity> days;
  final Map<String, LoggedDayEntity> loggedDays;
  final int windowDays;
  final DateTime today;
  final AppPalette palette;

  const PeriodBalanceCard({
    super.key,
    required this.days,
    required this.loggedDays,
    required this.windowDays,
    required this.today,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: palette.textMuted);
    final balance = periodBalance(
      trackedDays: days,
      logged: loggedDays,
      windowDays: windowDays,
      today: today,
    );
    final energy = balance.energy;
    // Converted as sums, so the card reads in kcal or kJ throughout (#1362).
    final BalanceTotal shownEnergy = (
      intake: EnergyDisplay.convert(context, energy.intake),
      goal: EnergyDisplay.convert(context, energy.goal),
      days: energy.days,
      incomplete: energy.incomplete,
    );
    // The calories are the page's own and not shown without them.
    final shown = shownNutrients(context);
    final rows = [
      (
        s.trendsCaloriesLabel,
        shownEnergy,
        EnergyDisplay.unitLabel(context),
        Theme.of(context).colorScheme.primary,
      ),
      if (shown.carbs) (s.carbsLabel, balance.carbs, s.gramUnit, palette.carbs),
      if (shown.fat) (s.fatLabel, balance.fat, s.gramUnit, palette.fat),
      if (shown.protein)
        (s.proteinLabel, balance.protein, s.gramUnit, palette.protein),
    ];

    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AutoSizeText(
            s.trendsPeriodBalanceLabel,
            style: text.titleMedium,
            maxLines: 1,
            minFontSize: 12,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: Dimens.spacing4),
          if (balance.loggedDayCount == 0)
            Text(s.trendsPeriodNothingLogged, style: muted)
          else ...[
            Text(
              s.trendsPeriodDaysCounted(balance.loggedDayCount, windowDays),
              style: muted,
            ),
            if (balance.includesToday)
              Text(s.trendsPeriodTodayIncluded, style: muted),
            for (final (label, total, unit, color) in rows) ...[
              const SizedBox(height: Dimens.spacing16),
              _BalanceRow(
                label: label,
                total: total,
                unit: unit,
                loggedDayCount: balance.loggedDayCount,
                color: color,
                palette: palette,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _BalanceRow extends StatelessWidget {
  final String label;
  final BalanceTotal total;
  final String unit;
  final int loggedDayCount;
  final Color color;
  final AppPalette palette;

  const _BalanceRow({
    required this.label,
    required this.total,
    required this.unit,
    required this.loggedDayCount,
    required this.color,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final text = Theme.of(context).textTheme;
    final hasData = total.days > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: text.labelMedium,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 6),
        // The figures below say the same, and in full past the goal.
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: hasData ? (total.intake / total.goal).clamp(0.0, 1.0) : 0,
              minHeight: 8,
              backgroundColor: palette.surfaceMuted,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
        ),
        const SizedBox(height: 6),
        // Below the bar and free to wrap: over "All" these sums reach seven
        // digits, which would not fit beside the label.
        Text(
          hasData ? _figures(context) : s.notAvailableLabel,
          style: text.bodySmall?.copyWith(
            color: hasData ? palette.textStrong : palette.textMuted,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (hasData && total.days < loggedDayCount)
          Text(
            s.trendsPeriodBasedOnDays(total.days),
            style: text.bodySmall?.copyWith(color: palette.textMuted),
          ),
        if (total.incomplete)
          Text(
            s.trendsPeriodIncompleteNote,
            style: text.bodySmall?.copyWith(color: palette.textMuted),
          ),
      ],
    );
  }

  String _figures(BuildContext context) {
    final s = S.of(context);
    final format = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toString(),
    );
    final intake = total.intake.round();
    final goal = total.goal.round();
    // From the rounded figures, so the three on screen add up.
    final difference = intake - goal;
    final sums = '${format.format(intake)} / ${format.format(goal)} $unit';
    if (difference == 0) return sums;
    final amount = '${format.format(difference.abs())} $unit';
    return '$sums · ${difference > 0 ? s.trendsPeriodOverGoal(amount) : s.trendsPeriodUnderGoal(amount)}';
  }
}
