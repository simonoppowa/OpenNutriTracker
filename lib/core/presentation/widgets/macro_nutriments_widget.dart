import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/progress_ring.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/highlighted_nutrients.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_nutrients.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/nutrient_trend_card.dart';
import 'package:opennutritracker/generated/l10n.dart';

class MacroNutrientsView extends StatefulWidget {
  final double totalCarbsIntake;
  final double totalFatsIntake;
  final double totalProteinsIntake;
  final double totalCarbsGoal;
  final double totalFatsGoal;
  final double totalProteinsGoal;

  /// The day's totals of the nutrients the user put at a glance (#1312).
  final List<CalorieWidgetNutrient> highlights;

  const MacroNutrientsView({
    super.key,
    required this.totalCarbsIntake,
    required this.totalFatsIntake,
    required this.totalProteinsIntake,
    required this.totalCarbsGoal,
    required this.totalFatsGoal,
    required this.totalProteinsGoal,
    this.highlights = const [],
  });

  @override
  State<MacroNutrientsView> createState() => _MacroNutrientsViewState();
}

class _MacroNutrientsViewState extends State<MacroNutrientsView> {
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    // At a large font the rings stack, so their values are not cut off.
    final stack = MediaQuery.textScalerOf(context).scale(10) > 13;
    final shown = shownNutrients(context);
    final s = S.of(context);
    final totals = {for (final total in widget.highlights) total.id: total};
    final macros = [
      if (shown.carbs)
        _MacroRing(
          intake: widget.totalCarbsIntake,
          goal: widget.totalCarbsGoal,
          label: s.carbsLabel,
          color: palette.carbs,
          palette: palette,
        ),
      if (shown.fat)
        _MacroRing(
          intake: widget.totalFatsIntake,
          goal: widget.totalFatsGoal,
          label: s.fatLabel,
          color: palette.fat,
          palette: palette,
        ),
      if (shown.protein)
        _MacroRing(
          intake: widget.totalProteinsIntake,
          goal: widget.totalProteinsGoal,
          label: s.proteinLabel,
          color: palette.protein,
          palette: palette,
        ),
    ];
    final others = [
      for (final nutrient in highlightedNutrients(context))
        if (totals[nutrient.key] case final total?)
          _MacroRing(
            intake: total.consumed,
            goal: total.goal ?? 0,
            amounts: highlightAmountText(s, total),
            label: NutrientTrendCard.labelOf(s, nutrient),
            color: Theme.of(context).colorScheme.primary,
            palette: palette,
          ),
    ];
    Widget line(List<Widget> rings) => Flex(
      direction: stack ? Axis.vertical : Axis.horizontal,
      crossAxisAlignment: stack
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        for (final ring in rings) stack ? ring : Expanded(child: ring),
      ],
    );
    if (stack) return line([...macros, ...others]);
    final rows = [if (macros.isNotEmpty) macros, ...inPairs(others, fill: true)];
    return Column(
      children: [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) const SizedBox(height: Dimens.spacing8),
          line(row),
        ],
      ],
    );
  }
}

class _MacroRing extends StatelessWidget {
  final double intake;
  final double goal;

  /// Instead of whole grams of [intake] and [goal].
  final String? amounts;
  final String label;
  final Color color;
  final AppPalette palette;

  const _MacroRing({
    required this.intake,
    required this.goal,
    this.amounts,
    required this.label,
    required this.color,
    required this.palette,
  });

  double get _percent {
    if (!intake.isFinite || !goal.isFinite || intake <= 0 || goal <= 0) {
      return 0;
    } else if (intake > goal) {
      return 1;
    } else {
      return intake / goal;
    }
  }

  /// "eaten/goal g", or only what was eaten on a day without a goal (#1641).
  String get _amounts {
    if (amounts case final amounts?) return amounts;
    final eaten = intake.isFinite ? intake.toInt() : 0;
    if (goal == 0) return '$eaten g';
    return '$eaten/${goal.isFinite ? goal.toInt() : 0} g';
  }

  Widget _fit(Widget text) => amounts == null
      ? text
      : FittedBox(fit: BoxFit.scaleDown, child: text);

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        ProgressRing(
          radius: 15.0,
          lineWidth: 6.0,
          percent: _percent,
          progressColor: color,
          backgroundColor: palette.surfaceMuted,
        ),
        Flexible(
          child: Padding(
            padding: const EdgeInsets.all(Dimens.spacing4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // A longer amount shrinks before its unit is cut off.
                _fit(
                  Text(
                    _amounts,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleSmall?.copyWith(
                      color: palette.textStrong,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      textTheme.bodySmall?.copyWith(color: palette.textMuted),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
