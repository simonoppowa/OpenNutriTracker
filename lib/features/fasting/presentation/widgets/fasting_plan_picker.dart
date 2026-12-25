import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_plan_entity.dart';
import 'package:opennutritracker/features/fasting/presentation/widgets/fasting_stage_helpers.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Kompanion-style structured fasting plan selector (12:12, 14:10, 16:8,
/// 18:6, 20:4, 36h, and Custom).
class FastingPlanPicker extends StatelessWidget {
  final String? selectedPlanId;
  final int? customHours;
  final ValueChanged<FastingPlanEntity> onSelectPlan;
  final VoidCallback onSelectCustom;

  const FastingPlanPicker({
    super.key,
    required this.selectedPlanId,
    required this.customHours,
    required this.onSelectPlan,
    required this.onSelectCustom,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final primary = Theme.of(context).colorScheme.primary;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.fastingPlansTitle,
          style: textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: palette.textStrong,
          ),
        ),
        const SizedBox(height: Dimens.spacing12),
        LayoutBuilder(
          builder: (context, constraints) {
            const spacing = Dimens.spacing12;
            final cardWidth = (constraints.maxWidth - spacing) / 2;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final plan in FastingPlanEntity.presets)
                  SizedBox(
                    width: cardWidth,
                    child: _PlanCard(
                      identifier: 'fasting-preset-${plan.fastHours}h',
                      title: plan.ratioLabel,
                      subtitle: plan.eatHours > 0
                          ? l10n.fastingPlanWindowLabel(
                              plan.fastHours,
                              plan.eatHours,
                            )
                          : l10n.fastingPlanExtendedLabel(plan.fastHours),
                      badge: plan.isPopular
                          ? l10n.fastingPlanPopularBadge
                          : FastingUiHelpers.planLevelLabel(l10n, plan.level),
                      isPopular: plan.isPopular,
                      isSelected:
                          customHours == null && selectedPlanId == plan.id,
                      palette: palette,
                      primary: primary,
                      onTap: () => onSelectPlan(plan),
                    ),
                  ),
                SizedBox(
                  width: cardWidth,
                  child: _PlanCard(
                    identifier: 'fasting-preset-custom',
                    title: customHours != null
                        ? '${customHours}h'
                        : l10n.fastingPresetCustom,
                    subtitle: l10n.fastingPresetCustom,
                    badge: l10n.fastingPlanLevelExtended,
                    isPopular: false,
                    isSelected: customHours != null,
                    palette: palette,
                    primary: primary,
                    onTap: onSelectCustom,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _PlanCard extends StatelessWidget {
  final String identifier;
  final String title;
  final String subtitle;
  final String badge;
  final bool isPopular;
  final bool isSelected;
  final AppPalette palette;
  final Color primary;
  final VoidCallback onTap;

  const _PlanCard({
    required this.identifier,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.isPopular,
    required this.isSelected,
    required this.palette,
    required this.primary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      identifier: identifier,
      child: AppCard(
        onTap: onTap,
        color: isSelected ? primary.withValues(alpha: 0.12) : palette.surface,
        bordered: true,
        padding: const EdgeInsets.all(Dimens.spacing16),
        child: Container(
          decoration: BoxDecoration(borderRadius: Dimens.borderRadiusS),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: AutoSizeText(
                      title,
                      maxLines: 1,
                      minFontSize: 14,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: isSelected ? primary : palette.textStrong,
                      ),
                    ),
                  ),
                  const SizedBox(width: Dimens.spacing8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Dimens.spacing8,
                      vertical: Dimens.spacing4,
                    ),
                    decoration: BoxDecoration(
                      color: isPopular
                          ? primary.withValues(alpha: 0.16)
                          : palette.surfaceMuted,
                      borderRadius: Dimens.borderRadiusS,
                    ),
                    child: Text(
                      badge,
                      style: textTheme.labelSmall?.copyWith(
                        color: isPopular ? primary : palette.textMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Dimens.spacing8),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall?.copyWith(color: palette.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
