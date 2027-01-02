import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';

/// A nutrient the Trends chart can show (#1507): everything a logged food
/// stores except energy, which has a chart of its own.
enum TrendsNutrient {
  carbs(null, 'g'),
  fat(null, 'g'),
  protein(null, 'g'),
  fiber(NutrientPanelKeys.fiber, 'g'),
  sugar(NutrientPanelKeys.sugar, 'g'),
  saturatedFat(NutrientPanelKeys.saturatedFat, 'g'),
  monounsaturatedFat('monounsaturated_fat', 'g'),
  polyunsaturatedFat('polyunsaturated_fat', 'g'),
  transFat('trans_fat', 'g'),
  cholesterol('cholesterol', 'mg'),
  sodium(NutrientPanelKeys.sodium, 'mg'),
  potassium(NutrientPanelKeys.potassium, 'mg'),
  calcium(NutrientPanelKeys.calcium, 'mg'),
  magnesium(NutrientPanelKeys.magnesium, 'mg'),
  iron(NutrientPanelKeys.iron, 'mg'),
  zinc('zinc', 'mg'),
  phosphorus('phosphorus', 'mg'),
  vitaminA('vitamin_a', 'µg'),
  vitaminC('vitamin_c', 'mg'),
  vitaminD(NutrientPanelKeys.vitaminD, 'µg'),
  vitaminB6('vitamin_b6', 'mg'),
  vitaminB12(NutrientPanelKeys.vitaminB12, 'µg'),
  niacin('niacin', 'mg'),
  thiamin(NutrientPanelKeys.thiamin, 'mg'),
  riboflavin(NutrientPanelKeys.riboflavin, 'mg'),
  pantothenicAcid(NutrientPanelKeys.pantothenicAcid, 'mg'),
  folateTotal('folate_total', 'µg'),
  vitaminE(NutrientPanelKeys.vitaminE, 'mg'),
  vitaminK('vitamin_k', 'µg'),
  copper(NutrientPanelKeys.copper, 'mg'),
  manganese(NutrientPanelKeys.manganese, 'mg'),
  selenium(NutrientPanelKeys.selenium, 'µg');

  /// The key of the nutrient's switch in Settings → Nutrients. Null for the
  /// macros, which have none.
  final String? key;
  final String unit;

  const TrendsNutrient(this.key, this.unit);

  /// The nutrients to offer. The switches in Settings → Nutrients
  /// ([visibility]) decide about those on the Diary panel, and "Show
  /// Micronutrients" about the ones only a food's own page lists, as they do
  /// on those two screens.
  static List<TrendsNutrient> visible({
    required Map<String, bool> visibility,
    required bool showMicronutrients,
  }) => [
    for (final nutrient in values)
      if (nutrient.key == null ||
          ((visibility[nutrient.key] ?? true) &&
              (showMicronutrients ||
                  NutrientPanelKeys.all.contains(nutrient.key))))
        nutrient,
  ];

  /// The value per 100 g or ml in [n], null when the food does not say.
  double? per100(MealNutrimentsEntity n) => switch (this) {
    carbs => n.carbohydrates100,
    fat => n.fat100,
    protein => n.proteins100,
    fiber => n.fiber100,
    sugar => n.sugars100,
    saturatedFat => n.saturatedFat100,
    monounsaturatedFat => n.monounsaturatedFat100,
    polyunsaturatedFat => n.polyunsaturatedFat100,
    transFat => n.transFat100,
    cholesterol => n.cholesterol100,
    sodium => n.sodium100,
    potassium => n.potassium100,
    calcium => n.calcium100,
    magnesium => n.magnesium100,
    iron => n.iron100,
    zinc => n.zinc100,
    phosphorus => n.phosphorus100,
    vitaminA => n.vitaminA100,
    vitaminC => n.vitaminC100,
    vitaminD => n.vitaminD100,
    vitaminB6 => n.vitaminB6100,
    vitaminB12 => n.vitaminB12100,
    niacin => n.niacin100,
    thiamin => n.thiamin100,
    riboflavin => n.riboflavin100,
    pantothenicAcid => n.pantothenicAcid100,
    folateTotal => n.folateTotal100,
    vitaminE => n.vitaminE100,
    vitaminK => n.vitaminK100,
    copper => n.copper100,
    manganese => n.manganese100,
    selenium => n.selenium100,
  };
}
