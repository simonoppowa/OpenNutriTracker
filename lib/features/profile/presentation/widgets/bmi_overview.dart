import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/presentation/sources_screen.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_info_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The BMI number on the You tab. The WHO category and its risk level are one
/// tap away, on [BmiInfoScreen], next to the note on muscle mass (#1753).
class BMIOverview extends StatelessWidget {
  final double bmiValue;
  final UserNutritionalStatus nutritionalStatus;

  const BMIOverview({
    super.key,
    required this.bmiValue,
    required this.nutritionalStatus,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final ringColor = _ringColor(context, palette);
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(Dimens.spacing32),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: ringColor.withValues(alpha: isDark ? 0.22 : 0.16),
            border: Border.all(
              color: ringColor.withValues(alpha: 0.45),
              width: 2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${bmiValue.roundToPrecision(1)}',
                style: text.displaySmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: palette.textStrong,
                ),
              ),
              Text(
                S.of(context).bmiLabel,
                style: text.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: palette.textMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Dimens.spacing8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // The only way to the WHO category since #1753, so it carries a
            // label: the ring's colour says nothing to a screen reader.
            _CardLink(
              identifier: 'profile-bmi-details',
              tooltip: S.of(context).bmiDetailsLabel,
              icon: Icons.info_outline_rounded,
              color: palette.textMuted,
              destination: const BmiInfoScreen(),
            ),
            // The book, as for the sources elsewhere on this tab. A second
            // round icon was hard to tell from the first.
            _CardLink(
              identifier: 'profile-bmi-sources',
              tooltip: S.of(context).sourcesIconTooltip,
              icon: Icons.menu_book_rounded,
              color: palette.textMuted,
              destination: const SourcesScreen(),
            ),
          ],
        ),
      ],
    );
  }

  /// The single colour the BMI ring and its border lean on. A healthy reading
  /// rests on the active accent (so it follows the picker / Material You); the
  /// rest of the scale shades toward the theme's error colour as risk climbs,
  /// matching the rest of the calm-flat surfaces rather than Material's
  /// container roles.
  Color _ringColor(BuildContext context, AppPalette palette) {
    final scheme = Theme.of(context).colorScheme;
    switch (nutritionalStatus) {
      case UserNutritionalStatus.normalWeight:
        return scheme.primary;
      case UserNutritionalStatus.underWeight:
      case UserNutritionalStatus.preObesity:
      case UserNutritionalStatus.obesityClassI:
      case UserNutritionalStatus.obesityClassII:
      case UserNutritionalStatus.obesityClassIII:
        return scheme.error;
    }
  }
}

class _CardLink extends StatelessWidget {
  final String identifier;
  final String tooltip;
  final IconData icon;
  final Color color;
  final Widget destination;

  const _CardLink({
    required this.identifier,
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.destination,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      identifier: identifier,
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon, size: 22),
        color: color,
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => destination)),
      ),
    );
  }
}
