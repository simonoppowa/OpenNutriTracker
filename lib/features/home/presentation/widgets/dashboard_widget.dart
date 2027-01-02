import 'package:animated_flip_counter/animated_flip_counter.dart';
import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/progress_ring.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/day_spacing.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/highlighted_nutrients.dart';
import 'package:opennutritracker/core/utils/weekday_name.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_nutrients.dart';
import 'package:opennutritracker/features/home/domain/entity/nutrient_contribution_entity.dart';
import 'package:opennutritracker/features/home/presentation/screens/nutrient_contributions_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/kcal_goal_info_screen.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/nutrient_trend_card.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

class DashboardWidget extends StatefulWidget {
  final double totalKcalDaily;
  final double totalKcalLeft;
  final double totalKcalSupplied;
  final double totalKcalBurned;
  final double totalCarbsIntake;
  final double totalFatsIntake;
  final double totalProteinsIntake;
  final double totalCarbsGoal;
  final double totalFatsGoal;
  final double totalProteinsGoal;

  /// The ISO weekday whose own target [totalKcalDaily] is, or null (#749).
  final int? kcalTargetWeekday;
  /// The day's logged foods, which a macro tile breaks its total into
  /// (#1266).
  final List<IntakeEntity> intakes;

  /// The day's totals of the nutrients the user put at a glance (#1312).
  final List<CalorieWidgetNutrient> highlights;

  /// For a food's details, opened from a macro's contributions.
  final bool usesImperialUnits;

  const DashboardWidget({
    super.key,
    required this.totalKcalSupplied,
    required this.totalKcalBurned,
    required this.totalKcalDaily,
    required this.totalKcalLeft,
    required this.totalCarbsIntake,
    required this.totalFatsIntake,
    required this.totalProteinsIntake,
    required this.totalCarbsGoal,
    required this.totalFatsGoal,
    required this.totalProteinsGoal,
    this.kcalTargetWeekday,
    this.intakes = const [],
    this.highlights = const [],
    this.usesImperialUnits = false,
  });

  @override
  State<DashboardWidget> createState() => _DashboardWidgetState();
}

class _DashboardWidgetState extends State<DashboardWidget> {
  void _openKcalGoalInfoScreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const KcalGoalInfoScreen(),
      ),
    );
  }

  void _openNutrientContributions(MacroNutrient nutrient, double total, double goal) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NutrientContributionsScreen(
          nutrient: nutrient,
          intakes: widget.intakes,
          total: total,
          goal: goal,
          day: DateTime.now(),
          usesImperialUnits: widget.usesImperialUnits,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!shownNutrients(context).energy) return _buildTilesOnly(context);

    double kcalValue = 0;
    double gaugeValue = 0;
    final energyUnit = context.watch<EnergyUnitProvider>().energyUnit;
    final unitLabel = energyUnit.label(S.of(context));
    String kcalLabelText = energyUnit == EnergyUnit.kcal
        ? S.of(context).kcalLeftLabel
        : '$unitLabel ${S.of(context).energyLeftLabel}';

    if (widget.totalKcalLeft > widget.totalKcalDaily) {
      kcalValue = widget.totalKcalDaily;
      gaugeValue = 0;
    } else if (widget.totalKcalLeft < 0) {
      kcalValue = widget.totalKcalLeft.abs();
      gaugeValue = 1;
      kcalLabelText = energyUnit == EnergyUnit.kcal
          ? S.of(context).kcalTooMuchLabel
          : '$unitLabel ${S.of(context).energyTooMuchLabel}';
    } else {
      kcalValue = widget.totalKcalLeft;
      gaugeValue =
          (widget.totalKcalDaily - widget.totalKcalLeft) / widget.totalKcalDaily;
    }
    final displayValue = energyUnit.fromKcal(kcalValue);
    final displaySupplied = energyUnit.fromKcal(widget.totalKcalSupplied);
    final displayBurned = energyUnit.fromKcal(widget.totalKcalBurned);
    final tiles = _tiles(context);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final textTheme = Theme.of(context).textTheme;
    final spacing = DaySpacing.of(context);
    final progressColor = widget.totalKcalLeft < 0
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.primary;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        Dimens.spacing16,
        spacing.overviewTop,
        Dimens.spacing16,
        Dimens.spacing4,
      ),
      child: Column(
        children: [
          AppCard(
            // Less below: the link there brings its own space, being as high
            // as a finger needs. On a common phone these pixels decide whether
            // the water button still fits under the dashboard (#530).
            padding: EdgeInsets.fromLTRB(
              Dimens.spacing24,
              spacing.cardTop,
              Dimens.spacing24,
              spacing.cardBottom,
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    // Two equal halves; each stat pins itself to its card
                    // edge via its own cross-axis alignment. A Spacer next
                    // to loose-fit Flexible children would leave the spare
                    // width at the row end and pull "burned" off the edge.
                    Expanded(
                      child: _MiniStat(
                        icon: Icons.arrow_downward_rounded,
                        value: '${displaySupplied.round()}',
                        label: S.of(context).suppliedLabel,
                        color: palette.proteinColor,
                      ),
                    ),
                    Expanded(
                      child: _MiniStat(
                        icon: Icons.local_fire_department_rounded,
                        value: '${displayBurned.round()}',
                        label: S.of(context).burnedLabel,
                        color: palette.carbsColor,
                        trailing: true,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: spacing.cardGap),
                Semantics(
                  identifier: 'home-kcal-gauge',
                  label: '${displayValue.round()} $kcalLabelText',
                  hint: S.of(context).settingsKcalGoalInfoLabel,
                  button: true,
                  excludeSemantics: true,
                  // excludeSemantics strips the GestureDetector's semantic
                  // tap action along with the rest of the subtree, so the
                  // node needs its own onTap for screen readers to be able
                  // to activate the button it announces.
                  onTap: _openKcalGoalInfoScreen,
                  // Tapping the gauge opens the calorie-goal transparency
                  // screen, so the central number on the dashboard is one
                  // tap away from its full derivation.
                  child: Tooltip(
                    message: S.of(context).settingsKcalGoalInfoLabel,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _openKcalGoalInfoScreen,
                      child: ProgressRing(
                        radius: 90,
                        lineWidth: 16,
                        percent: gaugeValue.clamp(0.0, 1.0),
                        // The dashboard's first-ever build of a session (a
                        // cold start, or landing on Home right after
                        // seeding/onboarding) must show the real value
                        // immediately — animating up from 0% every time
                        // reads as the data being wrong for a beat, not as
                        // a nice reveal. A later change (e.g. logging a
                        // meal) does fill the ring again from 0%.
                        animateToInitialPercent: false,
                        animationDuration: const Duration(milliseconds: 800),
                        curve: AppMotion.emphasized,
                        backgroundColor: palette.surfaceMuted,
                        progressColor: progressColor,
                        // The ring keeps its size while the text follows
                        // the font setting, so a large font is scaled down
                        // to stay clear of the ring. The padding is the
                        // ring's 16 and a gap of 8; at normal text size
                        // everything fits and nothing is scaled.
                        center: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Dimens.spacing24,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AnimatedFlipCounter(
                                  duration: const Duration(milliseconds: 800),
                                  curve: AppMotion.emphasized,
                                  value: displayValue.round(),
                                  textStyle: textTheme.displaySmall?.copyWith(
                                    height: 1,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  kcalLabelText,
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: palette.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.kcalTargetWeekday case final weekday?) ...[
                  const SizedBox(height: Dimens.spacing12),
                  Text(
                    S.of(context).homeWeekdayKcalTargetLabel(
                          weekdayName(context, weekday),
                        ),
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall
                        ?.copyWith(color: palette.textMuted),
                  ),
                ],
                // The gauge tap above is easy to miss, and users who pick
                // "lose weight" keep asking where the target comes from
                // (#1308), so the same screen also gets a visible link.
                Semantics(
                  identifier: 'home-kcal-goal-info',
                  child: TextButton.icon(
                    onPressed: _openKcalGoalInfoScreen,
                    icon: const Icon(Icons.info_outline_rounded, size: 18),
                    label: Text(
                      S.of(context).settingsKcalGoalInfoLabel,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (tiles.isNotEmpty) ...[
            SizedBox(height: spacing.tilesTop),
            _tileRows(context, tiles),
          ],
        ],
      ),
    );
  }

  /// The rows of tiles: the macros that are shown, then the nutrients put at
  /// a glance (#1312).
  List<List<Widget>> _tiles(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final s = S.of(context);
    final shown = shownNutrients(context);
    final highlighted = highlightedNutrients(context);
    final totals = {
      for (final total in widget.highlights) total.id: total,
    };

    Widget macro(
      MacroNutrient nutrient,
      String label,
      Color color,
      double intake,
      double goal,
    ) => _MacroTile(
      label: label,
      amount: '${intake.toInt()}/${goal.toInt()} g',
      progress: goal <= 0 ? 0 : (intake / goal).clamp(0.0, 1.0),
      color: color,
      palette: palette,
      identifier: 'home-macro-${nutrient.name}',
      onTap: () => _openNutrientContributions(nutrient, intake, goal),
    );

    final macros = [
      if (shown.carbs)
        macro(
          MacroNutrient.carbs,
          s.carbsLabel,
          palette.carbs,
          widget.totalCarbsIntake,
          widget.totalCarbsGoal,
        ),
      if (shown.fat)
        macro(
          MacroNutrient.fat,
          s.fatLabel,
          palette.fat,
          widget.totalFatsIntake,
          widget.totalFatsGoal,
        ),
      if (shown.protein)
        macro(
          MacroNutrient.protein,
          s.proteinLabel,
          palette.protein,
          widget.totalProteinsIntake,
          widget.totalProteinsGoal,
        ),
    ];
    final others = [
      for (final nutrient in highlighted)
        // Missing only until Home has reloaded for a new choice.
        if (totals[nutrient.key] case final total?)
          _MacroTile(
            label: NutrientTrendCard.labelOf(s, nutrient),
            amount: highlightAmountText(s, total),
            progress: highlightProgress(total),
            color: Theme.of(context).colorScheme.primary,
            palette: palette,
            identifier: 'home-nutrient-${total.id}',
          ),
    ];
    return [
      if (macros.isNotEmpty) macros,
      ...inPairs(others, fill: !_stacksTiles(context)),
    ];
  }

  /// At a large font the tiles stack, so their labels and values are not
  /// broken mid-word.
  bool _stacksTiles(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(10) > 13;

  Widget _tileRows(BuildContext context, List<List<Widget>> rows) {
    final stack = _stacksTiles(context);
    const gap = SizedBox(width: Dimens.spacing12, height: Dimens.spacing12);
    Widget line(List<Widget> tiles) => Flex(
      direction: stack ? Axis.vertical : Axis.horizontal,
      crossAxisAlignment: stack
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.center,
      children: [
        for (final (index, tile) in tiles.indexed) ...[
          if (index > 0) gap,
          stack ? tile : Expanded(child: tile),
        ],
      ],
    );
    return Column(
      children: [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) gap,
          line(row),
        ],
      ],
    );
  }

  /// The dashboard while the calories are hidden (#1312): the tiles alone,
  /// with no empty gauge, or nothing when there are none either.
  Widget _buildTilesOnly(BuildContext context) {
    final tiles = _tiles(context);
    if (tiles.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Dimens.spacing16,
        Dimens.spacing8,
        Dimens.spacing16,
        Dimens.spacing4,
      ),
      child: _tileRows(context, tiles),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final Color color;
  final bool trailing;

  const _MiniStat({
    required this.icon,
    required this.value,
    required this.label,
    required this.color,
    this.trailing = false,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: trailing ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.16), shape: BoxShape.circle),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(height: 6),
        Text(value,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: textTheme.titleMedium),
        Text(label,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: textTheme.labelSmall),
      ],
    );
  }
}

class _MacroTile extends StatelessWidget {
  final String label;
  final String amount;

  /// 0 to 1.
  final double progress;
  final Color color;
  final AppPalette palette;
  final String identifier;

  /// Opens what the total is made of. Null for a tile that only shows.
  final VoidCallback? onTap;

  const _MacroTile({
    required this.label,
    required this.amount,
    required this.progress,
    required this.color,
    required this.palette,
    required this.identifier,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final spacing = DaySpacing.of(context);
    return Semantics(
      identifier: identifier,
      hint: onTap == null ? null : S.of(context).nutrientContributionsHint,
      button: onTap == null ? null : true,
      // A tile that only shows is one thing to a screen reader too.
      container: onTap == null,
      child: AppCard(
      onTap: onTap,
      borderRadius: Dimens.radiusM,
      padding: EdgeInsets.symmetric(
        horizontal: Dimens.spacing16,
        vertical: spacing.tilePadding,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 9, height: 9, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              // #589: three tiles share a phone's width, so a long label
              // (German "Kohlenhydrate") or a large font broke mid-word over
              // several lines. Shrink it onto one line instead.
              Expanded(
                child: AutoSizeText(
                  label,
                  style: textTheme.labelMedium,
                  maxLines: 1,
                  minFontSize: 9,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          SizedBox(height: spacing.tileGap),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: palette.surfaceMuted,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
          SizedBox(height: spacing.tileGap),
          // Scale the total down rather than wrap or ellipsize it: a lone
          // "g" on a second line or "1234/12…" misreads the same way the
          // clipped leading digit did (#589). Always as high as an unscaled
          // line, so that logging food does not move what is below (#530).
          IndexedStack(
            alignment: AlignmentDirectional.centerStart,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  amount,
                  maxLines: 1,
                  style: textTheme.bodySmall?.copyWith(color: palette.textStrong, fontWeight: FontWeight.w700),
                ),
              ),
              Text('0', maxLines: 1, style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
            ],
          ),
        ],
      ),
      ),
    );
  }
}
