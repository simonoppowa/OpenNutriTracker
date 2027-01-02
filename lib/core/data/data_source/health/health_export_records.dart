/// A logged meal as the platform health store takes it: nutrients in grams,
/// energy in kilocalories, and a time inside the diary day it belongs to. A
/// nutrient the food does not give is null, never 0.
class ExportedMeal {
  final ExportedMealSlot slot;
  final DateTime time;
  final String? name;
  final double? energyKcal;
  final double? carbsGram;
  final double? proteinGram;
  final double? fatGram;
  final double? fiberGram;
  final double? sugarGram;
  final double? saturatedFatGram;
  final double? sodiumGram;

  /// What else the food gives, in grams as well. Only what the store may be
  /// told, see `HealthService.writableNutrients`.
  final Map<ExportedNutrient, double> nutrients;

  const ExportedMeal({
    required this.slot,
    required this.time,
    this.name,
    this.energyKcal,
    this.carbsGram,
    this.proteinGram,
    this.fatGram,
    this.fiberGram,
    this.sugarGram,
    this.saturatedFatGram,
    this.sodiumGram,
    this.nutrients = const {},
  });

  /// Whether the food gave any figure at all. An unknown one is null, a
  /// known 0 is a figure.
  bool get hasNutrients =>
      nutrients.isNotEmpty ||
      [
        energyKcal,
        carbsGram,
        proteinGram,
        fatGram,
        fiberGram,
        sugarGram,
        saturatedFatGram,
        sodiumGram,
      ].any((value) => value != null);

  /// Everything the store is told, in a fixed order, for change detection.
  List<Object?> get fields => [
    slot.name,
    time.toIso8601String(),
    name,
    energyKcal,
    carbsGram,
    proteinGram,
    fatGram,
    fiberGram,
    sugarGram,
    saturatedFatGram,
    sodiumGram,
    // Only the known ones, so that a day without any reads as it did before
    // these were exported, and is not rewritten.
    for (final nutrient in ExportedNutrient.values)
      if (nutrients[nutrient] case final grams?) ...[nutrient.name, grams],
  ];
}

enum ExportedMealSlot { breakfast, lunch, dinner, snack }

/// The nutrients a meal is exported without where the store does not take
/// them or the user does not allow them, unlike the fields of [ExportedMeal].
enum ExportedNutrient {
  monounsaturatedFat,
  polyunsaturatedFat,
  transFat,
  cholesterol,
  potassium,
  magnesium,
  calcium,
  iron,
  zinc,
  phosphorus,
  vitaminA,
  vitaminC,
  vitaminD,
  vitaminB6,
  vitaminB12,
  niacin,
}

class ExportedWater {
  final DateTime time;
  final int millilitres;

  const ExportedWater({required this.time, required this.millilitres});

  List<Object?> get fields => [time.toIso8601String(), millilitres];
}

class ExportedWeight {
  final DateTime time;
  final double kilograms;

  const ExportedWeight({required this.time, required this.kilograms});

  List<Object?> get fields => ['weight', time.toIso8601String(), kilograms];
}
