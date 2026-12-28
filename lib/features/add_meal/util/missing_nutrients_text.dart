import 'package:flutter/widgets.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Says that a food lacks values it needs to be logged, and which (#1474).
/// Energy is named in the unit the user reads it in.
String missingNutrientsText(
  BuildContext context,
  List<RequiredNutrient> missing,
) {
  final s = S.of(context);
  final fields = [
    for (final nutrient in missing)
      switch (nutrient) {
        RequiredNutrient.energy => s.energyInUnitLabel(
          EnergyDisplay.unitLabel(context),
        ),
        RequiredNutrient.carbohydrates => s.carbohydrateLabel,
        RequiredNutrient.fat => s.fatLabel,
        RequiredNutrient.protein => s.proteinLabel,
      },
  ].join(', ');
  return '${s.missingProductInfoPer100g}\n${s.missingProductInfoFields(fields)}';
}
