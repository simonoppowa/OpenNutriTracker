import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_nutriments_table.dart';
import 'package:opennutritracker/features/recipes/util/missing_recipe_values.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

class RecipeNutritionSummary extends StatelessWidget {
  final MealNutrimentsEntity nutrimentsPer100;
  final double totalWeightG;

  /// Leaves out the values per 100 g, which need a real weight (#1751).
  final bool weightUnknown;

  /// The values an ingredient lacks, see [missingRecipeValues]. The total says
  /// that it is incomplete, and one that no ingredient has shows as missing.
  final List<RequiredNutrient> missing;

  const RecipeNutritionSummary({
    super.key,
    required this.nutrimentsPer100,
    required this.totalWeightG,
    this.weightUnknown = false,
    this.missing = const [],
  });

  double _total(double? per100) {
    return (per100 ?? 0) * totalWeightG / 100;
  }

  /// [text], or the placeholder when no ingredient has a value for [nutrient].
  String _known(RequiredNutrient nutrient, double? per100, String text) =>
      per100 == null && missing.contains(nutrient)
      ? missingNutrientPlaceholder
      : text;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = theme.colorScheme.primary;
    final shown = shownNutrients(context);
    if (!shown.energy && !shown.showsAnyMacro) return const SizedBox.shrink();
    // #177: energy values are stored as kcal; only the rendering layer
    // converts them to the unit the user has selected.
    final energyUnit = context.watch<EnergyUnitProvider>().energyUnit;
    final energyLabel = energyUnit.label(s);
    final energyTotalKcal = _total(nutrimentsPer100.energyKcal100);
    final energyTotalDisplay = energyUnit.fromKcal(energyTotalKcal);
    final energyPer100Kcal = nutrimentsPer100.energyKcal100 ?? 0;
    final energyPer100Display = energyUnit.fromKcal(energyPer100Kcal);
    final carbs = nutrimentsPer100.carbohydrates100;
    final fat = nutrimentsPer100.fat100;
    final protein = nutrimentsPer100.proteins100;
    String energyText(String text) =>
        _known(RequiredNutrient.energy, nutrimentsPer100.energyKcal100, text);
    String carbsText(String text) =>
        _known(RequiredNutrient.carbohydrates, carbs, text);
    String fatText(String text) => _known(RequiredNutrient.fat, fat, text);
    String proteinText(String text) =>
        _known(RequiredNutrient.protein, protein, text);
    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.recipeNutritionPreviewLabel,
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: Dimens.spacing16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (shown.energy)
                Expanded(
                  child: _NutrientCell(
                    value: energyText(energyTotalDisplay.toStringAsFixed(0)),
                    label: energyLabel,
                    color: accent,
                    palette: palette,
                  ),
                ),
              if (shown.carbs)
                Expanded(
                  child: _NutrientCell(
                    value: carbsText(_total(carbs).toStringAsFixed(0)),
                    label: '${s.carbsLabel} g',
                    color: palette.carbs,
                    palette: palette,
                  ),
                ),
              if (shown.fat)
                Expanded(
                  child: _NutrientCell(
                    value: fatText(_total(fat).toStringAsFixed(0)),
                    label: '${s.fatLabel} g',
                    color: palette.fat,
                    palette: palette,
                  ),
                ),
              if (shown.protein)
                Expanded(
                  child: _NutrientCell(
                    value: proteinText(_total(protein).toStringAsFixed(0)),
                    label: '${s.proteinLabel} g',
                    color: palette.protein,
                    palette: palette,
                  ),
                ),
            ],
          ),
          if (!weightUnknown) ...[
          Divider(height: Dimens.spacing24 + Dimens.spacing8, color: palette.border),
          Text(
            [
              s.recipeNutritionPer100Label,
              if (shown.energy)
                energyText('${energyPer100Display.toStringAsFixed(0)} $energyLabel'),
              if (shown.carbs)
                '${s.carbsLabelShort.toUpperCase()} ${carbsText('${(carbs ?? 0).toStringAsFixed(1)}g')}',
              if (shown.fat)
                '${s.fatLabelShort.toUpperCase()} ${fatText('${(fat ?? 0).toStringAsFixed(1)}g')}',
              if (shown.protein)
                '${s.proteinLabelShort.toUpperCase()} ${proteinText('${(protein ?? 0).toStringAsFixed(1)}g')}',
            ].join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(color: palette.textMuted),
          ),
          ],
          if (missing.isNotEmpty) ...[
            const SizedBox(height: Dimens.spacing8),
            Text(
              '${s.sharedMealPartialTotalLabel}\n'
              '${missingRecipeValuesText(context, missing)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.tertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NutrientCell extends StatelessWidget {
  final String value;
  final String label;
  final Color color;
  final AppPalette palette;

  const _NutrientCell({
    required this.value,
    required this.label,
    required this.color,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleLarge?.copyWith(color: color, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        // A word too wide for its cell at a large font shrinks rather than
        // losing its end ("Protei…").
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(color: palette.textMuted),
          ),
        ),
      ],
    );
  }
}
