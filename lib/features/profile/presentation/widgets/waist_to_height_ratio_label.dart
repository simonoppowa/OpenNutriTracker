import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The waist-to-height ratio under the BMI (#1629). A plain number: no
/// category, colour or advice, which wait for the decision in #1081.
class WaistToHeightRatioLabel extends StatelessWidget {
  final double ratio;

  const WaistToHeightRatioLabel({super.key, required this.ratio});

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    return Padding(
      padding: const EdgeInsets.only(top: Dimens.spacing12),
      child: Text(
        S
            .of(context)
            .waistToHeightRatioLabel(
              NumberFormat('0.00', localeTag).format(ratio),
            ),
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(color: palette.textMuted),
      ),
    );
  }
}
