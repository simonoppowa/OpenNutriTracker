import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/generated/l10n.dart';

class IngredientListItem extends StatelessWidget {
  final RecipeIngredientEntity ingredient;
  final VoidCallback? onEdit;
  final VoidCallback? onRemove;

  /// The amount is a model's estimate from a photo that nobody has
  /// confirmed yet. Shown until the ingredient is edited.
  final bool estimated;

  const IngredientListItem({
    super.key,
    required this.ingredient,
    this.onEdit,
    this.onRemove,
    this.estimated = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    final textTheme = Theme.of(context).textTheme;

    final meal = ingredient.snapshotMeal;
    final kcalPer100 = meal.nutriments.energyKcal100 ?? 0;
    final contributionKcal = kcalPer100 * ingredient.convertedAmountG / 100;
    final amountStr = ingredient.amount % 1 == 0
        ? ingredient.amount.toStringAsFixed(0)
        : ingredient.amount.toStringAsFixed(1);

    return Material(
      color: Colors.transparent,
      borderRadius: Dimens.borderRadiusM,
      child: InkWell(
        borderRadius: Dimens.borderRadiusM,
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing8, vertical: Dimens.spacing12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: Dimens.borderRadiusS,
                ),
                child: Icon(Icons.eco_rounded, color: accent, size: 22),
              ),
              const SizedBox(width: Dimens.spacing12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      meal.name ?? '?',
                      // What tells foods apart ("raw", "dried") often ends
                      // the name, so it wraps rather than being cut off.
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$amountStr ${ingredient.unit} · '
                      '${EnergyDisplay.formatWithUnit(context, contributionKcal)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(color: palette.textMuted),
                    ),
                    if (estimated) ...[
                      const SizedBox(height: Dimens.spacing4),
                      Semantics(
                        identifier: 'recipe-ingredient-estimated',
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Dimens.spacing8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .tertiaryContainer,
                            borderRadius: Dimens.borderRadiusS,
                          ),
                          child: Text(
                            S.of(context).recipeIngredientEstimatedLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelSmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onTertiaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onRemove != null)
                IconButton(
                  icon: Icon(Icons.delete_outline_rounded, color: palette.textMuted, size: 22),
                  tooltip: S.of(context).removeIngredientLabel,
                  onPressed: onRemove,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
