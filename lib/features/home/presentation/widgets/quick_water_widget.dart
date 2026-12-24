import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/log_water_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// #32: hydration button that sits next to the weight chip on the home
/// screen and fills the width it is given (#530). Reads `waterMlToday` and
/// `waterGoalMl` from `HomeLoadedState` so it stays consistent with whatever
/// logical day the rest of the home view is using.
class QuickWaterWidget extends StatelessWidget {
  final int waterMlToday;
  final int waterGoalMl;
  // #1306: water is a food volume, so it follows the food unit preference.
  final bool usesImperialUnits;

  const QuickWaterWidget({
    super.key,
    required this.waterMlToday,
    required this.waterGoalMl,
    this.usesImperialUnits = false,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final label = usesImperialUnits
        ? s.waterChipLabelFlOz(
            UnitCalc.mlToFlOz(waterMlToday.toDouble()).round(),
            UnitCalc.mlToFlOz(waterGoalMl.toDouble()).round(),
          )
        : s.waterChipLabel(waterMlToday, waterGoalMl);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      identifier: 'home-water-chip',
      // The row stretches this widget; keep the node to its own bounds.
      container: true,
      child: Material(
        color: Colors.transparent,
        borderRadius: Dimens.borderRadiusM,
        child: InkWell(
          borderRadius: Dimens.borderRadiusM,
          onTap: () => _showDialog(context),
          child: Container(
            constraints: const BoxConstraints(minHeight: Dimens.minTouchTarget),
            padding: const EdgeInsets.symmetric(
              horizontal: Dimens.spacing12,
              vertical: Dimens.spacing8,
            ),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: Dimens.borderRadiusM,
              border: Border.all(color: palette.border, width: Dimens.hairline),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.water_drop_rounded,
                  size: 24,
                  color: palette.protein,
                ),
                const SizedBox(width: Dimens.spacing8),
                Expanded(
                  child: AutoSizeText(
                    label,
                    maxLines: 1,
                    minFontSize: 10,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelLarge?.copyWith(
                      color: palette.textStrong,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: Dimens.spacing4),
                Semantics(
                  identifier: 'home-water-edit',
                  container: true,
                  child: Icon(Icons.add_rounded, size: 28, color: accent),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (_) => LogWaterDialog(usesImperialUnits: usesImperialUnits),
    );
  }
}
