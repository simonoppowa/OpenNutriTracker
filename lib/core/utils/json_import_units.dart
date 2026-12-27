import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

/// Brings a food from the JSON import into the units everything else is
/// stored in.
///
/// The import writes a food per 100 of the unit it was pasted in: per 100 oz
/// for `"unit": "oz"`. Logging, recipes and sharing take nutrients per 100 g
/// or ml, so 4 oz of such a food was logged as 113.4 times its energy per
/// ounce. A weight or a volume becomes g or ml here. A unit without a weight
/// ("piece", "slice", or one the app does not know) becomes a food counted in
/// servings (#1751): one of them, or `serving_size` of them, is one serving.
class JsonImportUnits {
  /// Units the import already stores the way the app reads them.
  static const _appUnits = {'g', 'ml', 'g/ml', 'gml'};

  /// [meal] in the app's units, the unit to log it in, and how many of that
  /// unit one pasted unit is: an amount times `perPasted` keeps its energy.
  ///
  /// Null when there is nothing to convert, which includes every food the
  /// import did not write. Those must not be touched: an FDC product can have
  /// `oz` as its unit too, with nutrients per 100 g.
  static ({MealEntity meal, String unit, double perPasted})? convert(
    MealEntity meal,
  ) {
    if (!_isPerPastedUnit(meal)) return null;
    final measure = _measureOf(meal.mealUnit!);
    final perPasted =
        measure?.size ??
        MealEntity.countedServing / (meal.servingQuantity ?? 1);
    final unit = measure?.unit ?? MealEntity.countedServingUnit;
    final quantity = double.parse(meal.mealQuantity!) * perPasted;
    // Without `serving_size` the pasted amount is offered as one serving, as
    // it is for a food pasted in grams.
    final serving = meal.servingQuantity == null
        ? quantity
        : meal.servingQuantity! * perPasted;
    final converted = MealEntity(
      code: meal.code,
      name: meal.name,
      brands: meal.brands,
      thumbnailImageUrl: meal.thumbnailImageUrl,
      mainImageUrl: meal.mainImageUrl,
      url: meal.url,
      mealQuantity: _short(quantity),
      mealUnit: unit,
      servingQuantity: serving,
      servingUnit: unit,
      servingSize: '${_short(serving)} $unit',
      nutriments: meal.nutriments.scaledBy(1 / perPasted),
      source: meal.source,
      backendSource: meal.backendSource,
      machineTranslatedName: meal.machineTranslatedName,
      localImagePath: meal.localImagePath,
      detailed: meal.detailed,
    );
    return (
      meal: measure == null ? converted.asCountedInServings() : converted,
      unit: unit,
      perPasted: perPasted,
    );
  }

  /// Whether the JSON import wrote [meal] in a unit of its own.
  ///
  /// Only the import stores a custom food with the pasted amount as its size
  /// and that amount, or `serving_size`, spelled out with the pasted unit as
  /// its serving. The food form saves g, ml or g/ml, and a food received by
  /// QR code has no serving text.
  static bool _isPerPastedUnit(MealEntity meal) {
    final unit = meal.mealUnit;
    if (meal.source != MealSourceEntity.custom ||
        unit == null ||
        _appUnits.contains(unit) ||
        meal.servingUnit != unit) {
      return false;
    }
    final quantity = double.tryParse(meal.mealQuantity ?? '');
    if (quantity == null || !quantity.isFinite || quantity <= 0) return false;
    final serving = meal.servingQuantity;
    if (serving == null) {
      return meal.servingSize == '${meal.mealQuantity} $unit';
    }
    return serving > 0 && meal.servingSize == '${_plain(serving)} $unit';
  }

  /// What one [pasted] unit is in g or ml, or null when it has no weight.
  static ({String unit, double size})? _measureOf(String pasted) {
    final spelling = pasted.toLowerCase().replaceAll(RegExp(r'[\s.]'), '');
    return switch (spelling) {
      'g' || 'gram' || 'grams' || 'gramme' || 'grammes' => (unit: 'g', size: 1),
      'kg' ||
      'kgs' ||
      'kilo' ||
      'kilos' ||
      'kilogram' ||
      'kilograms' => (unit: 'g', size: 1000),
      'mg' || 'milligram' || 'milligrams' => (unit: 'g', size: 0.001),
      'oz' || 'ounce' || 'ounces' => (unit: 'g', size: UnitCalc.ozToG(1)),
      // Not UnitCalc.lbsToKg, which rounds a pound to 450 g.
      'lb' ||
      'lbs' ||
      'pound' ||
      'pounds' => (unit: 'g', size: UnitCalc.ozToG(16)),
      'ml' ||
      'milliliter' ||
      'milliliters' ||
      'millilitre' ||
      'millilitres' => (unit: 'ml', size: 1),
      'cl' ||
      'centiliter' ||
      'centiliters' ||
      'centilitre' ||
      'centilitres' => (unit: 'ml', size: 10),
      'dl' ||
      'deciliter' ||
      'deciliters' ||
      'decilitre' ||
      'decilitres' => (unit: 'ml', size: 100),
      'l' ||
      'liter' ||
      'liters' ||
      'litre' ||
      'litres' => (unit: 'ml', size: 1000),
      'floz' ||
      'fluidounce' ||
      'fluidounces' => (unit: 'ml', size: UnitCalc.flOzToMl(1)),
      _ => null,
    };
  }

  /// [value] for a label: 85.0485, not 85.04849999999999.
  static String _short(double value) =>
      _plain(double.parse(value.toStringAsPrecision(8)));

  static String _plain(double value) => value == value.truncateToDouble()
      ? value.toInt().toString()
      : value.toString();
}
