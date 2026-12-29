import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Takes the place of a main page that could not read its data.
class PageLoadError extends StatelessWidget {
  final VoidCallback onRetry;

  /// Names the page's Retry button for UI drivers, e.g. `home-retry`.
  final String retryIdentifier;

  /// Shown above the error, for what the page still acts on.
  final String? title;

  const PageLoadError({
    super.key,
    required this.onRetry,
    required this.retryIdentifier,
    this.title,
  });

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        Dimens.spacing16,
        Dimens.spacing16,
        Dimens.spacing16,
        // Clear of the + button, which covers the middle of the last 28 dp.
        56 / 2 + Dimens.spacing32,
      ),
      child: Center(
        child: Column(
          children: [
            if (title != null)
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ErrorDialog(
              errorText: S.of(context).errorLoadingData,
              onRefreshPressed: onRetry,
              retryIdentifier: retryIdentifier,
            ),
          ],
        ),
      ),
    );
  }
}
