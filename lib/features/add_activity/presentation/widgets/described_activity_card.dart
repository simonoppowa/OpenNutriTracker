import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/features/add_activity/domain/usecase/log_described_activities_usecase.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/describe_activity_bloc.dart';
import 'package:opennutritracker/features/add_activity/util/activity_matcher.dart';
import 'package:opennutritracker/features/add_activity/util/activity_text_parser.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// One row of the described activities: what was typed, what it was read
/// as, and what is still open.
class DescribedActivityCard extends StatefulWidget {
  final DescribedActivityRow row;
  final double? burnedKcal;
  final bool enabled;
  final VoidCallback onChooseActivity;
  final ValueChanged<String> onMinutesChanged;
  final VoidCallback onRemove;

  const DescribedActivityCard({
    super.key,
    required this.row,
    required this.burnedKcal,
    required this.enabled,
    required this.onChooseActivity,
    required this.onMinutesChanged,
    required this.onRemove,
  });

  @override
  State<DescribedActivityCard> createState() => _DescribedActivityCardState();
}

class _DescribedActivityCardState extends State<DescribedActivityCard> {
  late final _minutesController = TextEditingController(
    text: widget.row.minutesText,
  );

  @override
  void dispose() {
    _minutesController.dispose();
    super.dispose();
  }

  String? _activityNote(S s) => switch (widget.row.match) {
    ActivityMatchKind.exact => null,
    ActivityMatchKind.likely => s.bulkAddUncertainLabel,
    ActivityMatchKind.ambiguous => s.describeActivitySeveralMatchesLabel,
    ActivityMatchKind.none => s.bulkAddNoMatchLabel,
  };

  String? _timeNote(S s) {
    if (widget.row.readAsClock) return s.describeActivityClockLabel;
    if (widget.row.isTimeFromAi) return s.describeActivityAiTimeLabel;
    return switch (widget.row.timeIssue) {
      null => null,
      ActivityTimeIssue.missing => s.bulkAddDefaultAmountLabel,
      ActivityTimeIssue.distance => s.describeActivityDistanceLabel,
      ActivityTimeIssue.unclear => s.describeActivityTimeUnclearLabel,
    };
  }

  String? _minutesError(S s) => switch (widget.row.minutesError) {
    null => null,
    MinutesError.invalid => s.bulkAddRowQuantityInvalid,
    MinutesError.tooSmall => s.bulkAddRowQuantityTooSmall,
    MinutesError.tooLarge => s.bulkAddRowQuantityTooLarge(maxActivityMinutes),
  };

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final row = widget.row;
    final theme = Theme.of(context);
    final palette = theme.brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    final kcal = widget.burnedKcal;
    final energy = Text(
      !showsEnergyAndMacros(context)
          ? ''
          : kcal == null
          ? '–'
          : EnergyDisplay.formatWithUnit(context, kcal),
      style: theme.textTheme.labelLarge?.copyWith(color: palette.textStrong),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: Dimens.spacing12),
      child: AppCard(
        padding: const EdgeInsets.all(Dimens.spacing16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: widget.enabled && !row.isSaved
                        ? widget.onChooseActivity
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: Dimens.spacing12,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            row.activity?.displayIcon ??
                                Icons.help_outline_rounded,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: Dimens.spacing12),
                          Expanded(
                            child: AutoSizeText(
                              row.activity?.getName(context) ??
                                  s.describeActivityChooseLabel,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: palette.textStrong,
                              ),
                              maxLines: 1,
                              minFontSize: 12,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (!row.isSaved)
                            const Icon(Icons.expand_more_rounded),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!row.isSaved)
                  IconButton(
                    tooltip: s.logTrayRemoveLabel,
                    onPressed: widget.enabled ? widget.onRemove : null,
                    icon: const Icon(Icons.close_rounded),
                  ),
              ],
            ),
            Text(
              '“${row.source}”',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.textMuted,
              ),
            ),
            if (row.isSaved)
              _Note(
                row.outcome == ActivityLogOutcome.savedWithoutGoal
                    ? s.describeActivitySavedWithoutGoalLabel
                    : s.describeActivitySavedLabel,
                icon: Icons.check_circle_outline_rounded,
              )
            else ...[
              if (row.outcome == ActivityLogOutcome.failed)
                _Note(
                  s.describeActivityNotSavedLabel,
                  icon: Icons.error_outline_rounded,
                  color: theme.colorScheme.error,
                ),
              if (_activityNote(s) case final note?) _Note(note),
              if (_timeNote(s) case final note?) _Note(note),
              if (row.stated case final stated?)
                _Note(s.describeActivityStatedLabel(stated)),
              const SizedBox(height: Dimens.spacing12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _minutesController,
                      enabled: widget.enabled,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                      ],
                      decoration: InputDecoration(
                        labelText: s.quantityLabel,
                        suffixText: s.minuteShortLabel,
                        errorText: _minutesError(s),
                        errorMaxLines: 3,
                      ),
                      onChanged: widget.onMinutesChanged,
                    ),
                  ),
                  const SizedBox(width: Dimens.spacing16),
                  energy,
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final String text;
  final IconData icon;
  final Color? color;

  const _Note(this.text, {this.icon = Icons.info_outline_rounded, this.color});

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: Dimens.spacing8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: Dimens.spacing8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
