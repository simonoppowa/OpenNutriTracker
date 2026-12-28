import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/presentation/sources_screen.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_category_color.dart';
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
    final ringColor = nutritionalStatus.getColor(Theme.of(context).brightness);
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(Dimens.spacing32),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: ringColor.withValues(alpha: isDark ? 0.22 : 0.16),
            // Opaque: at partial alpha the ring falls under the 3:1 contrast a
            // meaningful graphic needs on the canvas.
            border: Border.all(color: ringColor, width: 2),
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
                // Not textMuted, which drops below 4.5:1 on the tinted fill.
                style: text.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: palette.textStrong,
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
