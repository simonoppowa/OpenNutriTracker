import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/generated/l10n.dart';

class DailyKcalOverview extends StatelessWidget {
  final double dayKcalConsumed;
  final double dayKcalGoal;
  final double currentSelectionKcal;

  const DailyKcalOverview({
    super.key,
    required this.dayKcalConsumed,
    required this.dayKcalGoal,
    required this.currentSelectionKcal,
  });

  /// The two lines grow to 1.5 times their size with a large font. The app
  /// bar stays on the screen while the page scrolls, so it cannot take more.
  static TextScaler _textScalerOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);

  /// The height for the app bar to set aside: the bar with both of its lines,
  /// measured, so the font and a large text size count.
  static double heightOf(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final lineHeight = MediaQuery.maybeLineHeightScaleFactorOverrideOf(context);
    double measure(String text, TextStyle? style) {
      final line = TextPainter(
        text: TextSpan(
          text: text,
          style: style?.copyWith(height: lineHeight),
        ),
        textDirection: Directionality.of(context),
        textScaler: _textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout();
      final height = line.height;
      line.dispose();
      return height;
    }

    // The padding, the progress bar and the two gaps.
    const fixed = Dimens.spacing8 * 4 + Dimens.spacing4;
    return (fixed +
            measure(
              S.of(context).mealDetailDayTotalLabel('0', '0'),
              textTheme.labelLarge,
            ) +
            measure(
              S.of(context).mealDetailCurrentSelectionLabel('0'),
              textTheme.labelSmall,
            ))
        .ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    if (dayKcalGoal <= 0) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    final textTheme = Theme.of(context).textTheme;

    final projected = dayKcalConsumed + currentSelectionKcal;

    final consumedFactor = (dayKcalConsumed / dayKcalGoal).clamp(0.0, 1.0);
    final projectedFactor = (projected / dayKcalGoal).clamp(0.0, 1.0);

    final hasLiveSelection = currentSelectionKcal > 0;

    return Container(
      color: palette.surface,
      padding: const EdgeInsets.fromLTRB(
        Dimens.spacing16,
        Dimens.spacing8,
        Dimens.spacing16,
        Dimens.spacing8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Dimens.radiusS),
            child: SizedBox(
              height: 8,
              child: Stack(
                children: [
                  Container(color: palette.surfaceMuted),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: projectedFactor,
                    child: Container(color: accent.withValues(alpha: 0.45)),
                  ),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: consumedFactor,
                    child: Container(color: accent),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Dimens.spacing8),
          // Each line stays one line, which is what [heightOf] counts on.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              S.of(context).mealDetailDayTotalLabel(
                    projected.toStringAsFixed(0),
                    dayKcalGoal.toStringAsFixed(0),
                  ),
              style: textTheme.labelLarge?.copyWith(
                color: accent,
                fontWeight: FontWeight.w700,
              ),
              textScaler: _textScalerOf(context),
            ),
          ),
          if (hasLiveSelection) ...[
            const SizedBox(height: Dimens.spacing4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                S.of(context).mealDetailCurrentSelectionLabel(
                      currentSelectionKcal.toStringAsFixed(0),
                    ),
                style: textTheme.labelSmall?.copyWith(color: palette.textMuted),
                textScaler: _textScalerOf(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
