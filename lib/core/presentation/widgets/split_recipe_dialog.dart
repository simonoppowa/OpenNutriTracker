import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/usecase/split_recipe_intake_usecase.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Asks before a logged recipe is replaced by its ingredients (#1264), and
/// says so when their nutrition differs from what was logged.
class SplitRecipeDialog extends StatelessWidget {
  final RecipeSplit split;

  const SplitRecipeDialog({super.key, required this.split});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final before = EnergyDisplay.formatWithUnit(
      context,
      split.original.totalKcal,
    );
    final after = EnergyDisplay.formatWithUnit(context, split.totalKcal);
    return AlertDialog(
      scrollable: true,
      title: Text(s.splitRecipeDialogTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.splitRecipeDialogContent),
          if (!split.keepsNutrition) ...[
            const SizedBox(height: 16),
            Text(
              before == after
                  ? s.splitRecipeNutrientsChangedLabel
                  : shownNutrients(context).energy
                  ? s.splitRecipeChangedLabel(before, after)
                  : s.splitRecipeChangedNoFigureLabel,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(s.dialogOKLabel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.dialogCancelLabel),
        ),
      ],
    );
  }
}
