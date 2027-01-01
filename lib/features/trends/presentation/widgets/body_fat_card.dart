import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/body_fat_target_summary.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/body_fat_trend_chart.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Body fat on the Trends page (#1287). The page leaves it out until there is
/// a reading, so people who do not use the log never see it.
class BodyFatCard extends StatelessWidget {
  final List<BodyFatLogEntity> entries;
  final int rangeDays;
  final double? target;

  const BodyFatCard({
    super.key,
    required this.entries,
    required this.rangeDays,
    this.target,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AutoSizeText(
                  S.of(context).bodyFatLabel,
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 1,
                  minFontSize: 12,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Semantics(
                identifier: 'trends-body-fat-history',
                // Tight bounds, as on the weight card's button.
                container: true,
                child: IconButton(
                  tooltip: S.of(context).bodyFatHistoryTitle,
                  icon: const Icon(Icons.chevron_right_rounded),
                  onPressed: () => Navigator.of(
                    context,
                  ).pushNamed(NavigationOptions.bodyFatHistoryRoute),
                ),
              ),
            ],
          ),
          BodyFatTrendChart(
            entries: entries,
            windowDays: rangeDays,
            target: target,
          ),
          if (target case final target?)
            BodyFatTargetSummary(entries: entries, target: target),
        ],
      ),
    );
  }
}
