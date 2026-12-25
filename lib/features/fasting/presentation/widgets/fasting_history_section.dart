import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_plan_entity.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_session_entity.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_stage_entity.dart';
import 'package:opennutritracker/features/fasting/presentation/widgets/fasting_stage_helpers.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Neutral fasting history & summary statistics section. Intentionally avoids
/// streak counters or "failed/broken" framing.
class FastingHistorySection extends StatelessWidget {
  final List<FastingSessionEntity> history;
  final Duration totalFasted;
  final ValueChanged<FastingSessionEntity> onTapSession;

  const FastingHistorySection({
    super.key,
    required this.history,
    required this.totalFasted,
    required this.onTapSession,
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
          l10n.fastingHistoryTitle,
          style: textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: palette.textStrong,
          ),
        ),
        const SizedBox(height: Dimens.spacing12),
        if (history.isEmpty)
          AppCard(
            padding: const EdgeInsets.all(Dimens.spacing20),
            child: Center(
              child: Text(
                l10n.fastingHistoryEmpty,
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(color: palette.textMuted),
              ),
            ),
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  label: l10n.fastingStatsSessions,
                  value: history.length.toString(),
                  palette: palette,
                  accent: primary,
                ),
              ),
              const SizedBox(width: Dimens.spacing12),
              Expanded(
                child: _StatTile(
                  label: l10n.fastingStatsTotalTime,
                  value: FastingUiHelpers.formatShortDuration(
                    l10n,
                    totalFasted,
                  ),
                  palette: palette,
                  accent: primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: Dimens.spacing12),
          Semantics(
            identifier: 'fasting-history-list',
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: history.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(height: Dimens.spacing8),
              itemBuilder: (context, index) {
                final session = history[index];
                return _HistoryItemCard(
                  session: session,
                  palette: palette,
                  primary: primary,
                  onTap: () => onTapSession(session),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final AppPalette palette;
  final Color accent;

  const _StatTile({
    required this.label,
    required this.value,
    required this.palette,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelMedium?.copyWith(color: palette.textMuted),
          ),
          const SizedBox(height: Dimens.spacing4),
          AutoSizeText(
            value,
            maxLines: 1,
            minFontSize: 14,
            overflow: TextOverflow.ellipsis,
            style: textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryItemCard extends StatelessWidget {
  final FastingSessionEntity session;
  final AppPalette palette;
  final Color primary;
  final VoidCallback onTap;

  const _HistoryItemCard({
    required this.session,
    required this.palette,
    required this.primary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final textTheme = Theme.of(context).textTheme;
    final dateStr = DateFormat.MMMd().add_jm().format(session.startedAt);
    final duration = session.actualDuration.isNegative
        ? Duration.zero
        : session.actualDuration;
    final durationStr = FastingUiHelpers.formatShortDuration(l10n, duration);
    final stage = FastingStageEntity.stageForElapsed(duration);
    final stageName = FastingUiHelpers.stageTitle(l10n, stage.type);
    final plan = FastingPlanEntity.byId(session.planId);

    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(Dimens.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AutoSizeText(
                  plan != null
                      ? '${plan.ratioLabel} · $durationStr'
                      : durationStr,
                  maxLines: 1,
                  minFontSize: 12,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: palette.textStrong,
                  ),
                ),
              ),
              const SizedBox(width: Dimens.spacing8),
              if (session.mood != null)
                Padding(
                  padding: const EdgeInsets.only(right: Dimens.spacing8),
                  child: Icon(
                    FastingUiHelpers.moodIcon(session.mood!),
                    size: 18,
                    color: primary,
                  ),
                ),
              Text(
                dateStr,
                style: textTheme.bodySmall?.copyWith(color: palette.textMuted),
              ),
            ],
          ),
          const SizedBox(height: Dimens.spacing4),
          Text(
            l10n.fastingStageReached(stageName),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodySmall?.copyWith(color: palette.textMuted),
          ),
          if (session.note != null && session.note!.isNotEmpty) ...[
            const SizedBox(height: Dimens.spacing8),
            Text(
              session.note!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(color: palette.textStrong),
            ),
          ],
        ],
      ),
    );
  }
}
