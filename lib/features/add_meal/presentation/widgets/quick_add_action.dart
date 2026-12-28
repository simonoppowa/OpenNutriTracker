import 'package:flutter/material.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The "Quick add" button in the add-food and add-activity app bars.
///
/// The bar lays out its buttons first and gives [title] what is left, so a
/// long label or large text squeezes the title out and then overflows.
/// The label is therefore written out only while the whole title fits next to
/// it; otherwise the button is an icon with the label as its tooltip.
class QuickAddAction extends StatelessWidget {
  /// The handle UI drivers find the button by; it differs per screen.
  final String identifier;

  /// The app bar's title, as it is shown there.
  final String title;

  /// The width the bar has for its content. Passed in because AppBar hides
  /// the side cutouts of the display from the widgets inside it.
  final double barWidth;
  final VoidCallback onPressed;

  const QuickAddAction({
    super.key,
    required this.identifier,
    required this.title,
    required this.barWidth,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final label = S.of(context).quickAddCardLabel;
    return Semantics(
      identifier: identifier,
      child: _labelFits(context, label)
          ? TextButton(onPressed: onPressed, child: Text(label))
          : IconButton(
              onPressed: onPressed,
              icon: const Icon(Icons.bolt_rounded),
              tooltip: label,
            ),
    );
  }

  bool _labelFits(BuildContext context, String label) {
    final theme = Theme.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final labelStyle = theme.textTheme.labelLarge;

    // What AppBar sets aside: the back button, a margin on each side of the
    // title, and the icon button after this one. On the add-food screen that
    // one appears only once its state loads.
    final available =
        barWidth -
        kToolbarHeight -
        2 * NavigationToolbar.kMiddleSpacing -
        kMinInteractiveDimension;

    final titleWidth = _textWidth(
      context,
      title,
      theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge,
      // AppBar stops growing its title here.
      textScaler.clamp(maxScaleFactor: 1.34),
    );
    // TextButton's own padding, which narrows as the text grows.
    final padding = ButtonStyleButton.scaledPadding(
      const EdgeInsets.symmetric(horizontal: 12),
      const EdgeInsets.symmetric(horizontal: 8),
      const EdgeInsets.symmetric(horizontal: 4),
      textScaler.scale(labelStyle?.fontSize ?? 14) / 14,
    );
    final buttonWidth =
        _textWidth(context, label, labelStyle, textScaler) + padding.horizontal;

    return titleWidth + buttonWidth <= available;
  }

  double _textWidth(
    BuildContext context,
    String text,
    TextStyle? style,
    TextScaler textScaler,
  ) => TextPainter.computeWidth(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: textScaler,
    maxLines: 1,
    locale: Localizations.maybeLocaleOf(context),
  );
}
