import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/workout_import_report.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Says what an import did with the workouts it found, and why any were left
/// out. Before, a workout without calories, an empty health store and a
/// finished sync all looked the same (#1638).
class HealthSyncReport extends StatelessWidget {
  final WorkoutImportReport report;

  /// What the health store is called in front of the user.
  final String platformName;

  const HealthSyncReport({
    super.key,
    required this.report,
    required this.platformName,
  });

  /// How many workouts came in. "No new workouts" only where that is true:
  /// one left out for want of calories is new, it just can't be used.
  static String importedLabel(S s, WorkoutImportReport report) =>
      report.imported == 0 && report.hasUnusableWorkouts
      ? s.healthSyncNoneImportedLabel
      : s.healthSyncImportedCountLabel(report.imported);

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      identifier: 'health-sync-report',
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Dimens.spacing16,
          vertical: Dimens.spacing8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in _lines(context))
              Text(line, style: textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  List<String> _lines(BuildContext context) {
    final s = S.of(context);
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final from = report.from;
    final since = from == null ? '' : DateFormat.yMMMd(localeTag).format(from);
    if (report.found == 0) {
      return [s.healthSyncReportNothingFoundLabel(platformName, since)];
    }
    return [
      s.healthSyncReportFoundLabel(report.found, platformName, since),
      importedLabel(s, report),
      if (report.alreadyImported > 0)
        s.healthSyncReportAlreadyImportedLabel(report.alreadyImported),
      if (report.deletedEarlier > 0)
        s.healthSyncReportDeletedLabel(report.deletedEarlier),
      if (report.withoutDuration > 0)
        s.healthSyncReportNoDurationLabel(report.withoutDuration),
      if (report.withoutEnergy > 0) ...[
        s.healthSyncReportNoEnergyLabel(report.withoutEnergy, platformName),
        s.healthSyncReportNoEnergyHint(platformName),
      ],
    ];
  }
}
