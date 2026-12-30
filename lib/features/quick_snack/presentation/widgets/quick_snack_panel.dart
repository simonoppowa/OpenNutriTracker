import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/quick_snack/util/package_share.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// "How much of the package did you eat?", with the shares as buttons.
///
/// They can be tapped, or picked by sliding the finger that opened the panel
/// onto one. [shareKeys] lets the caller find the button under that finger,
/// which it reports back through [hovered].
class QuickSnackPanel extends StatelessWidget {
  final Map<int, GlobalKey> shareKeys;
  final ValueNotifier<int?> hovered;
  final ValueChanged<int> onChosen;

  const QuickSnackPanel({
    super.key,
    required this.shareKeys,
    required this.hovered,
    required this.onChosen,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final palette = theme.brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    return Semantics(
      identifier: 'quick-snack-panel',
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: s.quickSnackTitle,
      child: Material(
        color: palette.surface,
        shape: Dimens.shapeL,
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Dimens.spacing16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                s.quickSnackTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: Dimens.spacing4),
              Text(
                s.quickSnackHint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: Dimens.spacing12),
              // Two rows of four: eight in one row are too narrow to hit.
              _shareRow(context, const [1, 2, 3, 4]),
              const SizedBox(height: Dimens.spacing8),
              _shareRow(context, const [5, 6, 7, 8]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _shareRow(BuildContext context, List<int> shares) => Row(
    children: [
      for (final eighths in shares) ...[
        if (eighths != shares.first) const SizedBox(width: Dimens.spacing8),
        Expanded(child: _shareButton(context, eighths)),
      ],
    ],
  );

  Widget _shareButton(BuildContext context, int eighths) {
    final colors = Theme.of(context).colorScheme;
    // Not every voice reads "⅜"; "37.5%" is safe.
    final percent = (NumberFormat.percentPattern(
      Localizations.localeOf(context).toString(),
    )..maximumFractionDigits = 1).format(eighths / 8);
    return Semantics(
      identifier: 'quick-snack-share-$eighths',
      container: true,
      child: ValueListenableBuilder(
        valueListenable: hovered,
        builder: (context, hoveredShare, _) {
          final isHovered = hoveredShare == eighths;
          return FilledButton.tonal(
            key: shareKeys[eighths],
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, Dimens.minTouchTarget),
              padding: const EdgeInsets.all(Dimens.spacing4),
              // Both spelled out: the app's theme fills every FilledButton,
              // tonal ones too, with the accent colour.
              backgroundColor: isHovered
                  ? colors.primary
                  : colors.secondaryContainer,
              foregroundColor: isHovered
                  ? colors.onPrimary
                  : colors.onSecondaryContainer,
            ),
            onPressed: () => onChosen(eighths),
            child: FittedBox(
              child: Text(
                packageShareLabels[eighths]!,
                semanticsLabel: S.of(context).quickSnackShareLabel(percent),
                style: const TextStyle(fontSize: 22),
              ),
            ),
          );
        },
      ),
    );
  }
}
