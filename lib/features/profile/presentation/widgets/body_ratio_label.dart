import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';

/// A ratio of body measurements under the BMI (#1629). A plain number: no
/// category, colour or advice, which wait for the decision in #1081.
class BodyRatioLabel extends StatelessWidget {
  final String text;

  const BodyRatioLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    return Padding(
      padding: const EdgeInsets.only(top: Dimens.spacing12),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(color: palette.textMuted),
      ),
    );
  }
}
