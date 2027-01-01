import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/day_spacing.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/duration_display.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// A logged activity, rendered as a full-width row to match the meal rows: an
/// accent icon chip, the activity name and duration, and the burned energy.
class ActivityCard extends StatelessWidget {
  final UserActivityEntity activityEntity;
  final Function(BuildContext, UserActivityEntity) onItemLongPressed;
  final Function(BuildContext, UserActivityEntity)? onItemTapped;
  final Function(bool isDragging)? onItemDragCallback;
  final bool firstListElement;

  const ActivityCard({
    super.key,
    required this.activityEntity,
    required this.onItemLongPressed,
    required this.firstListElement,
    this.onItemTapped,
    this.onItemDragCallback,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(Dimens.radiusM);
    final spacing = DaySpacing.of(context);

    final card = Padding(
      padding: spacing.rowMargin,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onItemTapped != null
              ? () => onItemTapped!(context, activityEntity)
              : null,
          onLongPress: onItemDragCallback == null
              ? () => onItemLongPressed(context, activityEntity)
              : null,
          child: AppCard(
            borderRadius: Dimens.radiusM,
            padding: EdgeInsets.symmetric(
              horizontal: Dimens.spacing12,
              vertical: spacing.rowPadding,
            ),
            child: Row(
              children: [
                Container(
                  width: spacing.thumb,
                  height: spacing.thumb,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(Dimens.radiusS),
                  ),
                  child: Icon(
                    activityEntity.physicalActivityEntity.displayIcon,
                    color: accent,
                    size: 24,
                  ),
                ),
                const SizedBox(width: Dimens.spacing12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AutoSizeText(
                        activityEntity.physicalActivityEntity.getName(context),
                        style: textTheme.titleSmall?.copyWith(color: palette.textStrong),
                        maxLines: 1,
                        minFontSize: 11,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        // Custom activities can have no duration. An empty
                        // text still takes its line, so the row stays as
                        // tall as its neighbours.
                        activityEntity.duration > 0
                            ? formatMinutes(
                                S.of(context),
                                activityEntity.duration,
                              )
                            : '',
                        style: textTheme.bodySmall?.copyWith(color: palette.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Dimens.spacing8),
                if (shownNutrients(context).energy)
                  Text(
                    "🔥${EnergyDisplay.formatWithUnit(context, activityEntity.burnedKcal)}",
                    style: textTheme.labelMedium?.copyWith(
                      color: palette.textStrong,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    if (onItemDragCallback == null) return card;

    return LongPressDraggable<UserActivityEntity>(
      data: activityEntity,
      onDragStarted: () => onItemDragCallback!.call(true),
      onDragEnd: (_) => onItemDragCallback!.call(false),
      onDraggableCanceled: (velocity, offset) => onItemDragCallback!.call(false),
      feedback: Material(
        color: Colors.transparent,
        child: SizedBox(
          width: MediaQuery.of(context).size.width,
          child: Opacity(opacity: 0.85, child: card),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: card),
      child: card,
    );
  }
}
