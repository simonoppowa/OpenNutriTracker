import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The latest reading next to the user's own target, as two plain numbers
/// (#1287). On purpose no difference, no progress and no color that would
/// rate them. Also says in text what the chart's dashed line stands for.
class BodyFatTargetSummary extends StatelessWidget {
  /// In any order.
  final List<BodyFatLogEntity> entries;
  final double target;

  const BodyFatTargetSummary({
    super.key,
    required this.entries,
    required this.target,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final today = DateUtils.dateOnly(DateTime.now());
    // A day ahead of today comes from a wrong clock; the chart skips it too.
    final latest = maxBy(
      entries.where((entry) => !entry.day.isAfter(today)),
      (entry) => entry.day,
    );
    return Semantics(
      // One stop of its own for a screen reader. Without it, the numbers are
      // read in one go with the chart's axis labels.
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 24,
          runSpacing: 4,
          children: [
            if (latest != null)
              Text(
                s.bodyFatLatestReading(
                  formatBodyFatPercent(latest.percent, localeTag),
                ),
              ),
            Text(s.fastingTargetValue(formatBodyFatPercent(target, localeTag))),
          ],
        ),
      ),
    );
  }
}
