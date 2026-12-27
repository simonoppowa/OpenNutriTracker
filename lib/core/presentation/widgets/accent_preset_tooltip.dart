import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/accent_colors.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The name of a stored accent, or null for one that has none. Only
/// [originalGreen] has a name (#523).
String? accentName(BuildContext context, int argb) =>
    Color(argb) == originalGreen
    ? S.of(context).settingsAccentOriginalGreen
    : null;

/// Names the swatch of [preset] on long press and for screen readers, if it
/// has a name.
class AccentPresetTooltip extends StatelessWidget {
  final Color preset;
  final Widget child;

  const AccentPresetTooltip({
    super.key,
    required this.preset,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final name = accentName(context, preset.toARGB32());
    return name == null ? child : Tooltip(message: name, child: child);
  }
}
