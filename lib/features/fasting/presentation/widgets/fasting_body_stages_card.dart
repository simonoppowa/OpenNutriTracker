import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_stage_entity.dart';
import 'package:opennutritracker/features/fasting/presentation/widgets/fasting_stage_helpers.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Kompanion-style Body Stages tracker showing the active metabolic stage,
/// live stage progress, and an interactive hour-by-hour stage timeline.
class FastingBodyStagesCard extends StatefulWidget {
  final Duration elapsed;

  const FastingBodyStagesCard({super.key, required this.elapsed});

  @override
  State<FastingBodyStagesCard> createState() => _FastingBodyStagesCardState();
}

class _FastingBodyStagesCardState extends State<FastingBodyStagesCard> {
  FastingStageType? _inspectedStage;

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final primary = Theme.of(context).colorScheme.primary;
    final textTheme = Theme.of(context).textTheme;

    final current = FastingStageEntity.stageForElapsed(widget.elapsed);
    final selectedType = _inspectedStage ?? current.type;
    final selectedStage = FastingStageEntity.allStages.firstWhere(
      (s) => s.type == selectedType,
    );
    final selectedColor = FastingUiHelpers.stageColor(
      selectedStage.type,
      palette,
      primary,
    );
    final progress = selectedStage.progressAt(widget.elapsed);

    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AutoSizeText(
                  l10n.fastingBodyStagesTitle,
                  maxLines: 1,
                  minFontSize: 12,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: palette.textStrong,
                  ),
                ),
              ),
              const SizedBox(width: Dimens.spacing8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Dimens.spacing12,
                  vertical: Dimens.spacing4,
                ),
                decoration: BoxDecoration(
                  color: selectedColor.withValues(alpha: 0.14),
                  borderRadius: Dimens.borderRadiusS,
                ),
                child: Text(
                  FastingUiHelpers.stageHoursLabel(l10n, selectedStage),
                  style: textTheme.labelSmall?.copyWith(
                    color: selectedColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Dimens.spacing16),
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: FastingStageEntity.allStages.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(width: Dimens.spacing8),
              itemBuilder: (context, index) {
                final stage = FastingStageEntity.allStages[index];
                final isCompleted = stage.isCompletedAt(widget.elapsed);
                final isActive = stage.type == current.type;
                final isSelected = stage.type == selectedStage.type;
                final stageColor = FastingUiHelpers.stageColor(
                  stage.type,
                  palette,
                  primary,
                );
                return Semantics(
                  identifier: 'fasting-stage-${stage.type.name}',
                  child: InkWell(
                    borderRadius: Dimens.borderRadiusM,
                    onTap: () {
                      setState(() {
                        _inspectedStage = stage.type;
                      });
                    },
                    child: Container(
                      width: 64,
                      padding: const EdgeInsets.symmetric(
                        vertical: Dimens.spacing8,
                        horizontal: Dimens.spacing4,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? stageColor.withValues(alpha: 0.16)
                            : isCompleted || isActive
                            ? palette.surfaceMuted
                            : Colors.transparent,
                        borderRadius: Dimens.borderRadiusM,
                        border: Border.all(
                          color: isSelected
                              ? stageColor
                              : isActive
                              ? stageColor.withValues(alpha: 0.5)
                              : palette.border,
                          width: isSelected ? 1.5 : Dimens.hairline,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            isCompleted
                                ? Icons.check_circle_rounded
                                : FastingUiHelpers.stageIcon(stage.type),
                            size: 22,
                            color: isCompleted || isActive || isSelected
                                ? stageColor
                                : palette.textMuted,
                          ),
                          const SizedBox(height: Dimens.spacing4),
                          Text(
                            '${stage.startHour}h',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelSmall?.copyWith(
                              color: isActive || isSelected
                                  ? palette.textStrong
                                  : palette.textMuted,
                              fontWeight: isActive || isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: Dimens.spacing16),
          Row(
            children: [
              Icon(
                FastingUiHelpers.stageIcon(selectedStage.type),
                size: 20,
                color: selectedColor,
              ),
              const SizedBox(width: Dimens.spacing8),
              Expanded(
                child: AutoSizeText(
                  FastingUiHelpers.stageTitle(l10n, selectedStage.type),
                  maxLines: 1,
                  minFontSize: 12,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: palette.textStrong,
                  ),
                ),
              ),
              if (selectedStage.type == current.type) ...[
                const SizedBox(width: Dimens.spacing8),
                Text(
                  l10n.fastingStageCurrentBadge,
                  style: textTheme.labelSmall?.copyWith(
                    color: selectedColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: Dimens.spacing8),
          ClipRRect(
            borderRadius: Dimens.borderRadiusS,
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              color: selectedColor,
              backgroundColor: palette.surfaceMuted,
            ),
          ),
          const SizedBox(height: Dimens.spacing12),
          Text(
            FastingUiHelpers.stageDescription(l10n, selectedStage.type),
            style: textTheme.bodyMedium?.copyWith(color: palette.textMuted),
          ),
        ],
      ),
    );
  }
}
