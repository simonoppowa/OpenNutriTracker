import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/ai_assist_summary.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/add_activity/domain/usecase/read_activity_text_usecase.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/describe_activity_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The optional AI reading above the rows (#1757): the offer with exactly
/// what would be sent, the wait, why it gave nothing, or that it was used.
class ActivityAiPanel extends StatelessWidget {
  final DescribeActivityReviewState state;
  final VoidCallback onRead;
  final VoidCallback onCancel;
  final VoidCallback onUndo;

  const ActivityAiPanel({
    super.key,
    required this.state,
    required this.onRead,
    required this.onCancel,
    required this.onUndo,
  });

  static String _failureText(S s, ActivityAiFailure failure) =>
      switch (failure) {
        ActivityAiFailure.tooLong => s.describeActivityAiTooLongLabel(
          maxAiActivityTextLength,
        ),
        ActivityAiFailure.unavailable => s.describeActivityAiUnavailableLabel,
        ActivityAiFailure.insecureServer => s.bulkAddModelInsecureServerLabel,
        ActivityAiFailure.noAnswer => s.describeActivityAiNoAnswerLabel,
        ActivityAiFailure.serverTimeout => s.bulkAddModelTimedOutLabel,
        ActivityAiFailure.rateLimited => s.describeActivityAiRateLimitedLabel,
        ActivityAiFailure.keyRejected => s.bulkAddModelKeyRejectedLabel,
        ActivityAiFailure.noCredit => s.bulkAddModelNoCreditLabel,
        ActivityAiFailure.modelUnsupported => s.bulkAddModelUnsupportedLabel,
        ActivityAiFailure.refused => s.describeActivityAiRefusedLabel,
        ActivityAiFailure.cutOff => s.bulkAddModelCutOffLabel,
        ActivityAiFailure.unusableAnswer => s.describeActivityAiUnusableLabel,
        ActivityAiFailure.nothingFound => s.describeActivityAiNothingLabel,
      };

  @override
  Widget build(BuildContext context) {
    final ai = state.ai;
    if (ai == null) return const SizedBox.shrink();
    final s = S.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final destination = aiDestinationName(
      ai.destination.provider,
      ai.destination.endpoint,
    );
    final failure = ai.failure;
    final isTooLong = state.textForAi.length > maxAiActivityTextLength;

    final children = [
      if (ai.isReading) ...[
        Row(
          children: [
            const SizedBox(
              height: 18,
              width: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: Dimens.spacing12),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(s.describeActivityAiWaitingLabel(destination)),
              ),
            ),
          ],
        ),
        if (ai.destination.provider == AiProvider.ownServer)
          Padding(
            padding: const EdgeInsets.only(top: Dimens.spacing8),
            child: Text(s.bulkAddWaitModelLoadingLabel, style: muted),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Semantics(
            identifier: 'describe-activity-ai-cancel',
            child: TextButton(
              onPressed: onCancel,
              child: Text(s.bulkAddWaitCancelLabel),
            ),
          ),
        ),
      ] else if (ai.readText case final text?) ...[
        _IconLine(
          icon: Icons.auto_awesome_rounded,
          color: theme.colorScheme.primary,
          text: s.bulkAddReadByModelLabel,
        ),
        const SizedBox(height: Dimens.spacing4),
        Text('“${_oneLine(text)}”', style: muted),
        if (state.canUndoAi)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Semantics(
              identifier: 'describe-activity-ai-undo',
              child: TextButton(onPressed: onUndo, child: Text(s.undoLabel)),
            ),
          ),
      ] else if (state.canReadWithAi) ...[
        if (failure != null) ...[
          _IconLine(
            icon: Icons.error_outline_rounded,
            color: theme.colorScheme.error,
            text: _failureText(s, failure),
          ),
          const SizedBox(height: Dimens.spacing8),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Semantics(
            identifier: 'describe-activity-ai-read',
            child: OutlinedButton.icon(
              onPressed: onRead,
              icon: const Icon(Icons.auto_awesome_rounded),
              label: Text(s.describeActivityAiReadLabel),
            ),
          ),
        ),
        const SizedBox(height: Dimens.spacing4),
        Text(
          s.describeActivityAiSendsLabel(
            destination,
            _oneLine(state.textForAi),
          ),
          style: muted,
          // In full, except for one that is too long to be sent at all.
          maxLines: isTooLong ? 4 : null,
          overflow: isTooLong ? TextOverflow.ellipsis : null,
        ),
      ],
    ];
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: Dimens.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  static String _oneLine(String text) => text.replaceAll('\n', ', ');
}

class _IconLine extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _IconLine({
    required this.icon,
    required this.color,
    required this.text,
  });

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 20, color: color),
      const SizedBox(width: Dimens.spacing8),
      Expanded(child: Semantics(liveRegion: true, child: Text(text))),
    ],
  );
}
