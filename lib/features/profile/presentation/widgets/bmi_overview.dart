import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/presentation/sources_screen.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_category_color.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_info_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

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
        const SizedBox(height: Dimens.spacing16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: AutoSizeText(
                nutritionalStatus.getName(context),
                maxLines: 1,
                minFontSize: 14,
                overflow: TextOverflow.ellipsis,
                style: text.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: palette.textStrong,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(width: Dimens.spacing4),
            InkWell(
              borderRadius: Dimens.borderRadiusS,
              // Opens the transparency screen showing the BMI formula with
              // the user's own numbers and the full WHO classification —
              // richer than the static dialog this icon used to show.
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const BmiInfoScreen(),
                ),
              ),
              child: Tooltip(
                message: S.of(context).bmiInfoScreenTitle,
                child: Padding(
                  padding: const EdgeInsets.all(Dimens.spacing4),
                  child: Icon(
                    Icons.help_outline_rounded,
                    size: 22,
                    color: palette.textMuted,
                  ),
                ),
              ),
            ),
            InkWell(
              borderRadius: Dimens.borderRadiusS,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const SourcesScreen(),
                ),
              ),
              child: Tooltip(
                message: S.of(context).sourcesIconTooltip,
                child: Padding(
                  padding: const EdgeInsets.all(Dimens.spacing4),
                  child: Icon(
                    Icons.info_outline_rounded,
                    size: 22,
                    color: palette.textMuted,
                  ),
                ),
              ),
            ),
          ],
        ),
        Text(
          S.of(context).nutritionalStatusRiskLabel(
                nutritionalStatus.getRiskStatus(context),
              ),
          style: text.titleMedium?.copyWith(color: palette.textMuted),
        ),
      ],
    );
  }
}
