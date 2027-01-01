import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_import_review_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Brand and database of [meal], so that two foods of the same name can be
/// told apart. Null when neither is known.
String? foodOrigin(MealEntity meal) {
  final parts = [
    ?meal.brands,
    if (meal.source == MealSourceEntity.off)
      'Open Food Facts'
    else
      ?SPConst.foodSourceDisplayNames[meal.backendSource],
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// One ingredient of an imported recipe: the text from the file, the food
/// and amount it was matched to, and what is left to check.
class RecipeImportRowCard extends StatelessWidget {
  final RecipeImportRow row;
  final VoidCallback onChooseFood;
  final VoidCallback onSetAmount;
  final VoidCallback onConfirm;
  final VoidCallback onToggleLeftOut;

  const RecipeImportRowCard({
    super.key,
    required this.row,
    required this.onChooseFood,
    required this.onSetAmount,
    required this.onConfirm,
    required this.onToggleLeftOut,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final meal = row.meal;
    final origin = meal == null ? null : foodOrigin(meal);
    final showMatch = meal != null && !row.leftOut;

    return Card(
      margin: const EdgeInsets.only(bottom: Dimens.spacing8),
      child: Padding(
        padding: const EdgeInsets.all(Dimens.spacing12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    row.line.text.isEmpty
                        ? s.recipeFileImportUnreadable
                        : row.line.text,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (row.isCounted)
                  Icon(
                    Icons.check_circle_outline,
                    color: theme.colorScheme.primary,
                  ),
              ],
            ),
            if (showMatch) ...[
              const SizedBox(height: Dimens.spacing4),
              Text(meal.name ?? '?'),
              if (origin != null)
                Text(origin, style: theme.textTheme.bodySmall),
              if (!row.needsAmount)
                Text(_amount(context), style: theme.textTheme.bodySmall),
            ],
            for (final message in _messages(s))
              Padding(
                padding: const EdgeInsets.only(top: Dimens.spacing4),
                child: Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: row.leftOut || row.isSearching
                        ? null
                        : theme.colorScheme.error,
                  ),
                ),
              ),
            Wrap(
              children: [
                if (!row.leftOut && !row.isSearching) ...[
                  if (row.checks.isNotEmpty && !row.needsAmount)
                    TextButton(
                      onPressed: onConfirm,
                      child: Text(s.recipeFileImportConfirmAction),
                    ),
                  if (meal != null)
                    TextButton(
                      onPressed: onSetAmount,
                      child: Text(s.recipeFileImportAmountAction),
                    ),
                  TextButton(
                    onPressed: onChooseFood,
                    child: Text(
                      meal == null
                          ? s.recipeFileImportSearchAction
                          : s.bulkAddChooseFoodLabel,
                    ),
                  ),
                ],
                TextButton(
                  onPressed: onToggleLeftOut,
                  child: Text(
                    row.leftOut ? s.bulkAddIncludeLabel : s.bulkAddSkipLabel,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _amount(BuildContext context) {
    final amount = row.amount!;
    final number = amount.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    final kcal = row.kcal;
    return [
      '$number ${row.unit}',
      if (kcal != null && shownNutrients(context).energy)
        EnergyDisplay.formatWithUnit(context, kcal),
    ].join(' · ');
  }

  List<String> _messages(S s) => row.leftOut
      ? [s.recipeFileImportLeftOut]
      : row.isSearching
      ? [s.recipeFileImportSearching]
      : [
          if (row.hasNoFood) s.bulkAddNoMatchLabel,
          if (row.checks.contains(RecipeImportCheck.food))
            s.bulkAddUncertainLabel,
          if (row.needsAmount) s.recipeFileImportNeedsAmount,
          if (row.checks.contains(RecipeImportCheck.amount))
            s.recipeFileImportCheckAmount,
          if (row.checks.contains(RecipeImportCheck.energy))
            s.recipeFileImportNoEnergy,
        ];
}
