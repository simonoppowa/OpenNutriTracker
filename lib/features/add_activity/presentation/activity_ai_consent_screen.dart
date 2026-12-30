import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/ai_assist_summary.dart';
import 'package:opennutritracker/features/add_activity/domain/usecase/read_activity_text_usecase.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The agreement in front of the first described activity that is sent to a
/// model (#1757).
///
/// Separate from `AiConsentScreen`, which is about meals: what someone does
/// for exercise is another kind of data, and a yes to the one is no yes to
/// the other. What the provider does with a text is quoted from there, so
/// that there is only one version of it.
class ActivityAiConsentScreen extends StatelessWidget {
  final ActivityAiDestination destination;

  const ActivityAiConsentScreen({super.key, required this.destination});

  /// True only if the user agreed. Leaving the screen any other way is a no.
  static Future<bool> show(
    BuildContext context,
    ActivityAiDestination destination,
  ) async =>
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => ActivityAiConsentScreen(destination: destination),
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyLarge;
    final muted = body?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final provider = destination.provider;
    final endpoint = destination.endpoint;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          s.activityAiConsentTitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        toolbarHeight: MediaQuery.textScalerOf(context).scale(kToolbarHeight),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          children: [
            for (final (text, style) in [
              (
                s.activityAiConsentSentLabel(
                  aiDestinationName(provider, endpoint),
                ),
                body,
              ),
              (s.activityAiConsentNotSentLabel, body),
              (s.activityAiConsentHealthLabel, body),
              (s.activityAiConsentProviderLabel, muted),
              (
                aiDisclosureFor(
                  s,
                  provider: provider,
                  typedEndpoint: endpoint ?? '',
                ),
                muted,
              ),
              (s.activityAiConsentAgainLabel, muted),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: Text(text, style: style),
              ),
            const SizedBox(height: 8),
            Semantics(
              identifier: 'activity-ai-consent-agree',
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(s.aiConsentAgreeLabel),
              ),
            ),
            const SizedBox(height: 8),
            Semantics(
              identifier: 'activity-ai-consent-decline',
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(s.dialogCancelLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
