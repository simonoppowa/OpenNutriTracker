import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Points to the + button while nothing is logged. Low, so that Home shows it
/// without scrolling; its text wraps in full at a large text size.
/// Not always: in a running fast, where the quick-log row just fits under the
/// dashboard (393 wide: 852 to 896 high), the hint can end behind the +
/// button. Moving it would move the water row (#530).
class FirstLogHint extends StatelessWidget {
  const FirstLogHint({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Its own node. Otherwise the text joins the one around all of Home's top
    // and is read before the dashboard.
    return Semantics(
      container: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Dimens.spacing16,
            vertical: Dimens.spacing4,
          ),
          child: Row(
            children: [
              Icon(
                Icons.add_circle_outline_rounded,
                size: 24,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: Dimens.spacing12),
              Expanded(
                child: Text(
                  S.of(context).homeFirstMealHint,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
