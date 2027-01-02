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
import 'package:opennutritracker/core/utils/weekday_name.dart';
import 'package:opennutritracker/features/home/domain/entity/nutrient_contribution_entity.dart';
import 'package:opennutritracker/features/home/presentation/screens/nutrient_contributions_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/kcal_goal_info_screen.dart';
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

  /// For a food's details, opened from a macro's contributions.
  final bool usesImperialUnits;

  /// Whether [totalKcalDaily] is a target set for this date only (#749).
  final bool isKcalTargetForDate;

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
    this.isKcalTargetForDate = false,
    this.intakes = const [],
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
    if (!showsEnergyAndMacros(context)) return _buildProteinOnly(context);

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
    final kcalTargetLabel = switch (widget.kcalTargetWeekday) {
      final weekday? => S.of(context).homeWeekdayKcalTargetLabel(
          weekdayName(context, weekday),
        ),
      null when widget.isKcalTargetForDate =>
        S.of(context).homeDateKcalTargetLabel,
      null => null,
    };
    final displayValue = energyUnit.fromKcal(kcalValue);
    final displaySupplied = energyUnit.fromKcal(widget.totalKcalSupplied);
    final displayBurned = energyUnit.fromKcal(widget.totalKcalBurned);
    final stackMacros = MediaQuery.textScalerOf(context).scale(10) > 13;
    Widget fit(Widget tile) => stackMacros ? tile : Expanded(child: tile);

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
                if (kcalTargetLabel != null) ...[
                  const SizedBox(height: Dimens.spacing12),
                  Text(
                    kcalTargetLabel,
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
          SizedBox(height: spacing.tilesTop),
          // At a large font the tiles stack, so their labels and values are
          // not broken mid-word.
          Flex(
            direction: stackMacros ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: stackMacros
                ? CrossAxisAlignment.stretch
                : CrossAxisAlignment.center,
            children: [
              fit(
                _MacroTile(
                  label: S.of(context).carbsLabel,
                  intake: widget.totalCarbsIntake,
                  goal: widget.totalCarbsGoal,
                  color: palette.carbs,
                  palette: palette,
                  identifier: 'home-macro-carbs',
                  onTap: () => _openNutrientContributions(MacroNutrient.carbs, widget.totalCarbsIntake, widget.totalCarbsGoal),
                ),
              ),
              const SizedBox(width: Dimens.spacing12, height: Dimens.spacing12),
              fit(
                _MacroTile(
                  label: S.of(context).fatLabel,
                  intake: widget.totalFatsIntake,
                  goal: widget.totalFatsGoal,
                  color: palette.fat,
                  palette: palette,
                  identifier: 'home-macro-fat',
                  onTap: () => _openNutrientContributions(MacroNutrient.fat, widget.totalFatsIntake, widget.totalFatsGoal),
                ),
              ),
              const SizedBox(width: Dimens.spacing12, height: Dimens.spacing12),
              fit(
                _MacroTile(
                  label: S.of(context).proteinLabel,
                  intake: widget.totalProteinsIntake,
                  goal: widget.totalProteinsGoal,
                  color: palette.protein,
                  palette: palette,
                  identifier: 'home-macro-protein',
                  onTap: () => _openNutrientContributions(MacroNutrient.protein, widget.totalProteinsIntake, widget.totalProteinsGoal),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// What is left of the dashboard while calories, carbs and fat are hidden
  /// (#1312): the protein tile over the full width, with no empty gauge.
  Widget _buildProteinOnly(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Dimens.spacing16,
        Dimens.spacing8,
        Dimens.spacing16,
        Dimens.spacing4,
      ),
      child: _MacroTile(
        label: S.of(context).proteinLabel,
        intake: widget.totalProteinsIntake,
        goal: widget.totalProteinsGoal,
        color: palette.protein,
        palette: palette,
        identifier: 'home-macro-protein',
        onTap: () => _openNutrientContributions(MacroNutrient.protein, widget.totalProteinsIntake, widget.totalProteinsGoal),
      ),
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
  final double intake;
  final double goal;
  final Color color;
  final AppPalette palette;
  final String identifier;
  final VoidCallback onTap;

  const _MacroTile({
    required this.label,
    required this.intake,
    required this.goal,
    required this.color,
    required this.palette,
    required this.identifier,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final spacing = DaySpacing.of(context);
    final pct = (goal <= 0) ? 0.0 : (intake / goal).clamp(0.0, 1.0);
    return Semantics(
      identifier: identifier,
      hint: S.of(context).nutrientContributionsHint,
      button: true,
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
              value: pct,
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
                  '${intake.toInt()}/${goal.toInt()} g',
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
