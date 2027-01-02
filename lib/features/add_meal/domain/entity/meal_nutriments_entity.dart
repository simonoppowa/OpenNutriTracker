import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/features/add_meal/data/dto/fdc/fdc_const.dart';
import 'package:opennutritracker/features/add_meal/data/dto/fdc/fdc_food_nutriment_dto.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_product_nutriments_dto.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_food_dto.dart';

class MealNutrimentsEntity extends Equatable {
  final double? energyKcal100;

  final double? carbohydrates100;
  final double? fat100;
  final double? proteins100;
  final double? sugars100;
  final double? saturatedFat100;
  final double? fiber100;
  // #237: Extended lipid profile
  final double? monounsaturatedFat100;
  final double? polyunsaturatedFat100;
  final double? transFat100;
  final double? cholesterol100;
  // #237: Minerals (mg per 100g)
  final double? sodium100;
  final double? potassium100;
  final double? magnesium100;
  final double? calcium100;
  final double? iron100;
  final double? zinc100;
  final double? phosphorus100;
  // #237: Vitamins
  final double? vitaminA100; // µg RAE
  final double? vitaminC100; // mg
  final double? vitaminD100; // µg
  final double? vitaminB6100; // mg
  final double? vitaminB12100; // µg
  final double? niacin100; // mg (B3)
  // #1624: only Open Food Facts fills these for now.
  final double? thiamin100; // mg (B1)
  final double? riboflavin100; // mg (B2)
  final double? pantothenicAcid100; // mg (B5)

  /// µg of total folate, as a label states it. Not dietary folate
  /// equivalents (DFE), which count added folic acid 1.7 times: a source that
  /// gives those, like the backend, needs a field of its own.
  final double? folateTotal100;

  /// mg. US labels state alpha-tocopherol, EU labels alpha-tocopherol
  /// equivalents, and Open Food Facts does not say which one it holds.
  final double? vitaminE100;

  /// µg of vitamin K1 and K2 together. K1 alone, which the backend gives,
  /// needs a field of its own.
  final double? vitaminK100;
  final double? copper100; // mg
  final double? manganese100; // mg
  final double? selenium100; // µg

  double? get energyPerUnit => _getValuePerUnit(energyKcal100);

  double? get carbohydratesPerUnit => _getValuePerUnit(carbohydrates100);

  double? get fatPerUnit => _getValuePerUnit(fat100);

  double? get proteinsPerUnit => _getValuePerUnit(proteins100);

  /// Returns true when at least one of the extended micronutrient fields
  /// (lipid profile / minerals / vitamins from #237) has a value.
  bool get hasMicronutrientData =>
      monounsaturatedFat100 != null ||
      polyunsaturatedFat100 != null ||
      transFat100 != null ||
      cholesterol100 != null ||
      sodium100 != null ||
      potassium100 != null ||
      magnesium100 != null ||
      calcium100 != null ||
      iron100 != null ||
      zinc100 != null ||
      phosphorus100 != null ||
      vitaminA100 != null ||
      vitaminC100 != null ||
      vitaminD100 != null ||
      vitaminB6100 != null ||
      vitaminB12100 != null ||
      niacin100 != null ||
      thiamin100 != null ||
      riboflavin100 != null ||
      pantothenicAcid100 != null ||
      folateTotal100 != null ||
      vitaminE100 != null ||
      vitaminK100 != null ||
      copper100 != null ||
      manganese100 != null ||
      selenium100 != null;

  const MealNutrimentsEntity({
    required this.energyKcal100,
    required this.carbohydrates100,
    required this.fat100,
    required this.proteins100,
    required this.sugars100,
    required this.saturatedFat100,
    required this.fiber100,
    this.monounsaturatedFat100,
    this.polyunsaturatedFat100,
    this.transFat100,
    this.cholesterol100,
    this.sodium100,
    this.potassium100,
    this.magnesium100,
    this.calcium100,
    this.iron100,
    this.zinc100,
    this.phosphorus100,
    this.vitaminA100,
    this.vitaminC100,
    this.vitaminD100,
    this.vitaminB6100,
    this.vitaminB12100,
    this.niacin100,
    this.thiamin100,
    this.riboflavin100,
    this.pantothenicAcid100,
    this.folateTotal100,
    this.vitaminE100,
    this.vitaminK100,
    this.copper100,
    this.manganese100,
    this.selenium100,
  });

  factory MealNutrimentsEntity.empty() => const MealNutrimentsEntity(
        energyKcal100: null,
        carbohydrates100: null,
        fat100: null,
        proteins100: null,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      );

  /// Every value times [factor]; unknown ones stay unknown.
  MealNutrimentsEntity scaledBy(double factor) {
    double? scaled(double? value) => value == null ? null : value * factor;
    return MealNutrimentsEntity(
      energyKcal100: scaled(energyKcal100),
      carbohydrates100: scaled(carbohydrates100),
      fat100: scaled(fat100),
      proteins100: scaled(proteins100),
      sugars100: scaled(sugars100),
      saturatedFat100: scaled(saturatedFat100),
      fiber100: scaled(fiber100),
      monounsaturatedFat100: scaled(monounsaturatedFat100),
      polyunsaturatedFat100: scaled(polyunsaturatedFat100),
      transFat100: scaled(transFat100),
      cholesterol100: scaled(cholesterol100),
      sodium100: scaled(sodium100),
      potassium100: scaled(potassium100),
      magnesium100: scaled(magnesium100),
      calcium100: scaled(calcium100),
      iron100: scaled(iron100),
      zinc100: scaled(zinc100),
      phosphorus100: scaled(phosphorus100),
      vitaminA100: scaled(vitaminA100),
      vitaminC100: scaled(vitaminC100),
      vitaminD100: scaled(vitaminD100),
      vitaminB6100: scaled(vitaminB6100),
      vitaminB12100: scaled(vitaminB12100),
      niacin100: scaled(niacin100),
      thiamin100: scaled(thiamin100),
      riboflavin100: scaled(riboflavin100),
      pantothenicAcid100: scaled(pantothenicAcid100),
      folateTotal100: scaled(folateTotal100),
      vitaminE100: scaled(vitaminE100),
      vitaminK100: scaled(vitaminK100),
      copper100: scaled(copper100),
      manganese100: scaled(manganese100),
      selenium100: scaled(selenium100),
    );
  }

  /// Stored values that are NaN or infinite read back as null ("unknown").
  /// A custom meal saved with a base quantity of 0 was stored that way
  /// (#1254); read through unchanged, one such row turned every total it
  /// fed into NaN and threw in the widgets that round those totals.
  factory MealNutrimentsEntity.fromMealNutrimentsDBO(
    MealNutrimentsDBO nutriments,
  ) {
    double? finite(double? value) =>
        value != null && value.isFinite ? value : null;
    return MealNutrimentsEntity(
      energyKcal100: finite(nutriments.energyKcal100),
      carbohydrates100: finite(nutriments.carbohydrates100),
      fat100: finite(nutriments.fat100),
      proteins100: finite(nutriments.proteins100),
      sugars100: finite(nutriments.sugars100),
      saturatedFat100: finite(nutriments.saturatedFat100),
      fiber100: finite(nutriments.fiber100),
      monounsaturatedFat100: finite(nutriments.monounsaturatedFat100),
      polyunsaturatedFat100: finite(nutriments.polyunsaturatedFat100),
      transFat100: finite(nutriments.transFat100),
      cholesterol100: finite(nutriments.cholesterol100),
      sodium100: finite(nutriments.sodium100),
      potassium100: finite(nutriments.potassium100),
      magnesium100: finite(nutriments.magnesium100),
      calcium100: finite(nutriments.calcium100),
      iron100: finite(nutriments.iron100),
      zinc100: finite(nutriments.zinc100),
      phosphorus100: finite(nutriments.phosphorus100),
      vitaminA100: finite(nutriments.vitaminA100),
      vitaminC100: finite(nutriments.vitaminC100),
      vitaminD100: finite(nutriments.vitaminD100),
      vitaminB6100: finite(nutriments.vitaminB6100),
      vitaminB12100: finite(nutriments.vitaminB12100),
      niacin100: finite(nutriments.niacin100),
      thiamin100: finite(nutriments.thiamin100),
      riboflavin100: finite(nutriments.riboflavin100),
      pantothenicAcid100: finite(nutriments.pantothenicAcid100),
      folateTotal100: finite(nutriments.folateTotal100),
      vitaminE100: finite(nutriments.vitaminE100),
      vitaminK100: finite(nutriments.vitaminK100),
      copper100: finite(nutriments.copper100),
      manganese100: finite(nutriments.manganese100),
      selenium100: finite(nutriments.selenium100),
    );
  }

  factory MealNutrimentsEntity.fromOffNutriments(
    OFFProductNutrimentsDTO? offNutriments,
  ) {
    if (offNutriments == null) return MealNutrimentsEntity.empty();

    // 1. OFF product nutriments can either be String, int, double or null
    // 2. Extension function asDoubleOrNull does not work on a dynamic data
    // type, so cast to it Object?
    return MealNutrimentsEntity(
      energyKcal100: _offEnergyKcal(offNutriments),
      carbohydrates100:
          (offNutriments.carbohydrates_100g as Object?).asDoubleOrNull(),
      fat100: (offNutriments.fat_100g as Object?).asDoubleOrNull(),
      proteins100: (offNutriments.proteins_100g as Object?).asDoubleOrNull(),
      sugars100: (offNutriments.sugars_100g as Object?).asDoubleOrNull(),
      saturatedFat100:
          (offNutriments.saturated_fat_100g as Object?).asDoubleOrNull(),
      fiber100: (offNutriments.fiber_100g as Object?).asDoubleOrNull(),
      // #237: Extended lipid profile. These three are grams either way, so
      // they pass through like the macros above.
      monounsaturatedFat100:
          (offNutriments.monounsaturated_fat_100g as Object?).asDoubleOrNull(),
      polyunsaturatedFat100:
          (offNutriments.polyunsaturated_fat_100g as Object?).asDoubleOrNull(),
      transFat100: (offNutriments.trans_fat_100g as Object?).asDoubleOrNull(),
      cholesterol100: _gToMg(
        (offNutriments.cholesterol_100g as Object?).asDoubleOrNull(),
      ),
      // #237: Minerals
      sodium100: _gToMg(
        (offNutriments.sodium_100g as Object?).asDoubleOrNull(),
      ),
      potassium100: _gToMg(
        (offNutriments.potassium_100g as Object?).asDoubleOrNull(),
      ),
      magnesium100: _gToMg(
        (offNutriments.magnesium_100g as Object?).asDoubleOrNull(),
      ),
      calcium100: _gToMg(
        (offNutriments.calcium_100g as Object?).asDoubleOrNull(),
      ),
      iron100: _gToMg((offNutriments.iron_100g as Object?).asDoubleOrNull()),
      zinc100: _gToMg((offNutriments.zinc_100g as Object?).asDoubleOrNull()),
      phosphorus100: _gToMg(
        (offNutriments.phosphorus_100g as Object?).asDoubleOrNull(),
      ),
      // #237: Vitamins
      vitaminA100: _gToUg(
        (offNutriments.vitamin_a_100g as Object?).asDoubleOrNull(),
      ),
      vitaminC100: _gToMg(
        (offNutriments.vitamin_c_100g as Object?).asDoubleOrNull(),
      ),
      vitaminD100: _gToUg(
        (offNutriments.vitamin_d_100g as Object?).asDoubleOrNull(),
      ),
      vitaminB6100: _gToMg(
        (offNutriments.vitamin_b6_100g as Object?).asDoubleOrNull(),
      ),
      vitaminB12100: _gToUg(
        (offNutriments.vitamin_b12_100g as Object?).asDoubleOrNull(),
      ),
      niacin100: _gToMg(
        (offNutriments.niacin_100g as Object?).asDoubleOrNull(),
      ),
      // #1624: `folates` is total folate. `vitamin-b9` is the folic acid
      // alone and is not read: a label may state either or both, so neither
      // stands in for the other.
      thiamin100: _offTrace(
        offNutriments.vitamin_b1_100g,
        perGram: 1e3,
        dailyValue: 1.2,
      ),
      riboflavin100: _offTrace(
        offNutriments.vitamin_b2_100g,
        perGram: 1e3,
        dailyValue: 1.3,
      ),
      pantothenicAcid100: _offTrace(
        offNutriments.pantothenic_acid_100g,
        perGram: 1e3,
        dailyValue: 5,
      ),
      folateTotal100: _offTrace(
        offNutriments.folates_100g,
        perGram: 1e6,
        dailyValue: 400,
      ),
      vitaminE100: _offTrace(
        offNutriments.vitamin_e_100g,
        perGram: 1e3,
        dailyValue: 15,
      ),
      vitaminK100: _offTrace(
        offNutriments.vitamin_k_100g,
        perGram: 1e6,
        dailyValue: 120,
      ),
      copper100: _offTrace(
        offNutriments.copper_100g,
        perGram: 1e3,
        dailyValue: 0.9,
      ),
      manganese100: _offTrace(
        offNutriments.manganese_100g,
        perGram: 1e3,
        dailyValue: 2.3,
      ),
      selenium100: _offTrace(
        offNutriments.selenium_100g,
        perGram: 1e6,
        dailyValue: 55,
      ),
    );
  }

  /// More kJ than this in 100 g is an error, not a food: the limit Open Food
  /// Facts' own data quality check uses.
  static const _maxOffEnergyKj100 = 3911;

  /// The product's kcal value or, for a label that states only kJ, that one
  /// converted: Open Food Facts derives kJ from kcal, but not kcal from kJ.
  /// Not rounded, so that a user who reads kJ sees the label's number again.
  static double? _offEnergyKcal(OFFProductNutrimentsDTO offNutriments) {
    final kcal = (offNutriments.energy_kcal_100g as Object?).asDoubleOrNull();
    if (kcal != null && kcal >= 0) return kcal;

    for (final Object? value in [
      offNutriments.energy_kj_100g,
      offNutriments.energy_100g,
    ]) {
      final kj = value.asDoubleOrNull();
      if (kj != null && kj >= 0 && kj <= _maxOffEnergyKj100) {
        return UnitCalc.kjToKcal(kj);
      }
    }
    return null;
  }

  /// Open Food Facts normalises every `<nutrient>_100g` field to grams, while
  /// this entity carries each micronutrient in the unit the app displays it
  /// in: milligrams for the minerals, micrograms for vitamins A, D and B12.
  /// The field comments above are the reference for which is which.
  ///
  /// Without these two conversions a product's 2.1 mg of iron was stored as
  /// 0.0021 and its 5 µg of vitamin D as 0.000005, which is why vitamin D
  /// read `0.00µg` everywhere and why an OFF food contributed essentially
  /// nothing to the daily micronutrient panel (#716).
  ///
  /// The other two sources need no conversion: the Supabase view already
  /// pivots into the app's units, and FDC publishes these nutrients in mg and
  /// µg natively.
  static double? _gToMg(double? grams) => grams == null ? null : grams * 1000;

  static double? _gToUg(double? grams) =>
      grams == null ? null : grams * 1000000;

  /// One of the #1624 nutrients in the app's unit, [perGram] of which make a
  /// gram. Null, so unknown, for what is no usable amount:
  ///
  /// * 0. Products carry it as a placeholder: of the 100 most scanned ones
  ///   with 0 manganese, 96 also have 0 vitamin E, vitamin K, copper and
  ///   selenium, oat flakes, nuts and lentils among them. A US label may also
  ///   state 0 for anything below 2 % of the daily value.
  /// * A negative number.
  /// * More than a whole [dailyValue] in every single gram. That is a value
  ///   typed in the wrong unit, like carrots with 13 g of manganese. The cost
  ///   is that a high-dose supplement reads as unknown.
  ///
  /// [dailyValue] is the FDA's, as Open Food Facts lists it in its nutrient
  /// taxonomy (`dv_2016_value`). It is only this limit, not a reference the
  /// app shows; those are in `dri_reference.dart`.
  static double? _offTrace(
    Object? grams, {
    required double perGram,
    required double dailyValue,
  }) {
    final value = grams.asDoubleOrNull();
    if (value == null) return null;
    final amount = value * perGram;
    return amount > 0 && amount <= 100 * dailyValue ? amount : null;
  }

  /// Nutrients from the Supabase `food_summary` view. The view already
  /// pivots the canonical per-100g nutrient rows into flat columns in the
  /// app's units, so this is a straight field-for-field copy.
  factory MealNutrimentsEntity.fromSpFoodSummary(SpFoodDTO food) {
    return MealNutrimentsEntity(
      energyKcal100: food.energyKcal100,
      carbohydrates100: food.carbohydrates100,
      fat100: food.fat100,
      proteins100: food.proteins100,
      sugars100: food.sugars100,
      saturatedFat100: food.saturatedFat100,
      fiber100: food.fiber100,
      monounsaturatedFat100: food.monounsaturatedFat100,
      polyunsaturatedFat100: food.polyunsaturatedFat100,
      transFat100: food.transFat100,
      cholesterol100: food.cholesterol100,
      sodium100: food.sodium100,
      potassium100: food.potassium100,
      magnesium100: food.magnesium100,
      calcium100: food.calcium100,
      iron100: food.iron100,
      zinc100: food.zinc100,
      phosphorus100: food.phosphorus100,
      vitaminA100: food.vitaminA100,
      vitaminC100: food.vitaminC100,
      vitaminD100: food.vitaminD100,
      vitaminB6100: food.vitaminB6100,
      vitaminB12100: food.vitaminB12100,
      niacin100: food.niacin100,
    );
  }

  factory MealNutrimentsEntity.fromFDCNutriments(
    List<FDCFoodNutrimentDTO> fdcNutriment,
  ) {
    double? fdcAmount(int nutrientId) => fdcNutriment
        .firstWhereOrNull((nutriment) => nutriment.nutrientId == nutrientId)
        ?.amount;

    // FDC Food nutriments can have different values for Energy [Energy,
    // Energy (Atwater General Factors), Energy (Atwater Specific Factors)].
    // Prefer the most-precise Atwater value; fall back to raw total last.
    final energyTotal = fdcAmount(FDCConst.fdcKcalAtwaterSpecificId) ??
        fdcAmount(FDCConst.fdcKcalAtwaterGeneralId) ??
        fdcAmount(FDCConst.fdcTotalKcalId);

    return MealNutrimentsEntity(
      energyKcal100: energyTotal,
      carbohydrates100: fdcAmount(FDCConst.fdcTotalCarbsId),
      fat100: fdcAmount(FDCConst.fdcTotalFatId),
      proteins100: fdcAmount(FDCConst.fdcTotalProteinsId),
      sugars100: fdcAmount(FDCConst.fdcTotalSugarId),
      saturatedFat100: fdcAmount(FDCConst.fdcTotalSaturatedFatId),
      fiber100: fdcAmount(FDCConst.fdcTotalDietaryFiberId),
      // #237: Extended lipid profile
      monounsaturatedFat100: fdcAmount(FDCConst.fdcMonounsaturatedFatId),
      polyunsaturatedFat100: fdcAmount(FDCConst.fdcPolyunsaturatedFatId),
      transFat100: fdcAmount(FDCConst.fdcTransFatId),
      cholesterol100: fdcAmount(FDCConst.fdcCholesterolId),
      // #237: Minerals
      sodium100: fdcAmount(FDCConst.fdcSodiumId),
      potassium100: fdcAmount(FDCConst.fdcPotassiumId),
      magnesium100: fdcAmount(FDCConst.fdcMagnesiumId),
      calcium100: fdcAmount(FDCConst.fdcCalciumId),
      iron100: fdcAmount(FDCConst.fdcIronId),
      zinc100: fdcAmount(FDCConst.fdcZincId),
      phosphorus100: fdcAmount(FDCConst.fdcPhosphorusId),
      // #237: Vitamins
      vitaminA100: fdcAmount(FDCConst.fdcVitaminAId),
      vitaminC100: fdcAmount(FDCConst.fdcVitaminCId),
      vitaminD100: fdcAmount(FDCConst.fdcVitaminDId),
      vitaminB6100: fdcAmount(FDCConst.fdcVitaminB6Id),
      vitaminB12100: fdcAmount(FDCConst.fdcVitaminB12Id),
      niacin100: fdcAmount(FDCConst.fdcNiacinId),
    );
  }

  static double? _getValuePerUnit(double? valuePer100) {
    if (valuePer100 != null) {
      return valuePer100 / 100;
    } else {
      return null;
    }
  }

  @override
  List<Object?> get props => [
        energyKcal100,
        carbohydrates100,
        fat100,
        proteins100,
        sugars100,
        saturatedFat100,
        fiber100,
        monounsaturatedFat100,
        polyunsaturatedFat100,
        transFat100,
        cholesterol100,
        sodium100,
        potassium100,
        magnesium100,
        calcium100,
        iron100,
        zinc100,
        phosphorus100,
        vitaminA100,
        vitaminC100,
        vitaminD100,
        vitaminB6100,
        vitaminB12100,
        niacin100,
        thiamin100,
        riboflavin100,
        pantothenicAcid100,
        folateTotal100,
        vitaminE100,
        vitaminK100,
        copper100,
        manganese100,
        selenium100,
      ];
}

/// Outcome of running the three physical-plausibility checks against a
/// [MealNutrimentsEntity] parsed from a remote source (FDC via Supabase, OFF,
/// or the direct FDC API). When [isConsistent] is false, [failureReason]
/// names the first rule that tripped — that is the value to attach to a
/// Sentry breadcrumb so we can spot systematic upstream problems.
///
/// The rules come from issue #222 and are deliberately conservative: they
/// only fire on data that is physically impossible on a 100g basis, so a
/// borderline-noisy-but-plausible item is left alone.
class NutrimentsValidationResult {
  final bool isConsistent;
  final String? failureReason;

  const NutrimentsValidationResult.ok()
      : isConsistent = true,
        failureReason = null;

  const NutrimentsValidationResult.failed(this.failureReason)
      : isConsistent = false;
}

/// Tolerance applied to weight-summation and subset-of comparisons. Source
/// data is typically rounded to 0.1g or 1g, and the per-nutrient values do
/// not always sum exactly; a small slack keeps us from dropping items that
/// are merely noisy rather than corrupt.
const double _nutrimentsValidationToleranceG = 1.0;

/// Returns true when [nutriments] passes the three physical-plausibility
/// rules from issue #222:
///
///   1. `sugars100 <= carbohydrates100` (sugars are a subset of carbs)
///   2. `saturatedFat100 <= fat100` (sat fat is a subset of total fat)
///   3. `carbohydrates100 + fat100 + proteins100 <= 100g` (per-100g basis)
///
/// A null on either side of a comparison skips the rule (we cannot prove a
/// violation without both values). A small tolerance absorbs rounding from
/// the source.
///
/// Convenience wrapper around [validateNutriments] for callers that only
/// need the pass/fail bit.
bool isNutrimentsConsistent(MealNutrimentsEntity nutriments) =>
    validateNutriments(nutriments).isConsistent;

/// Full validation result. Use this when you need the failing rule name —
/// for example, to log a Sentry breadcrumb at the call site that dropped the
/// item from search results.
NutrimentsValidationResult validateNutriments(MealNutrimentsEntity nutriments) {
  final sugars = nutriments.sugars100;
  final carbs = nutriments.carbohydrates100;
  if (sugars != null && carbs != null && sugars > carbs + _nutrimentsValidationToleranceG) {
    return const NutrimentsValidationResult.failed('sugars_exceed_carbs');
  }

  final satFat = nutriments.saturatedFat100;
  final fat = nutriments.fat100;
  if (satFat != null && fat != null && satFat > fat + _nutrimentsValidationToleranceG) {
    return const NutrimentsValidationResult.failed('saturated_fat_exceeds_total_fat');
  }

  // Per-100g basis: the weight-bearing macros (carbs + fat + protein) cannot
  // sum to more than 100g. Fibre is intentionally excluded because it is
  // typically already inside the carbohydrate total in both FDC and OFF
  // accounting, so adding it would double-count. Micronutrients are in
  // mg/µg so they do not enter the sum.
  final protein = nutriments.proteins100;
  final macroSum = (carbs ?? 0) + (fat ?? 0) + (protein ?? 0);
  if (macroSum > 100 + _nutrimentsValidationToleranceG) {
    return const NutrimentsValidationResult.failed('macros_exceed_100g');
  }

  return const NutrimentsValidationResult.ok();
}

/// Maximum relative gap between declared and Atwater-computed energy before a
/// product is treated as data-incoherent for ranking. Deliberately generous:
/// across a sample of ~700 Open Food Facts products the legitimate noise floor
/// (energy/macro rounding, food-specific Atwater factors, the EU/US fibre-in-
/// carbs convention) reaches ~10-15%, while genuine data errors are gross
/// (77% to >20000%). 25% sits in the empty gap between the two, so it demotes
/// real errors without penalising correctly-entered data. The food editor's
/// warning on save uses the same limit.
const double atwaterEnergyTolerance = 0.25;

/// Relative difference between the declared energy and the energy implied by
/// the macros via the general Atwater factors (carbs 4, protein 4, fat 9
/// kcal/g). Fibre is not added separately for the same reason the macro-sum
/// check omits it — it is already inside the carbohydrate total here.
///
/// Returns null when there is nothing to judge (no declared kcal, or none of
/// the three macros present); callers should treat null as "no opinion" rather
/// than as inconsistent, so products with sparse data are ranked on the other
/// signals instead of being penalised.
double? atwaterEnergyRelativeError(MealNutrimentsEntity nutriments) {
  final energy = nutriments.energyKcal100;
  if (energy == null || energy <= 0) return null;
  final carbs = nutriments.carbohydrates100;
  final fat = nutriments.fat100;
  final protein = nutriments.proteins100;
  if (carbs == null && fat == null && protein == null) return null;

  final computed = 4 * (carbs ?? 0) + 4 * (protein ?? 0) + 9 * (fat ?? 0);
  return (energy - computed).abs() / energy;
}

/// True when a product's declared energy is coherent with its macros (within
/// [atwaterEnergyTolerance]) or cannot be judged. False only for products that
/// are computable AND diverge beyond the tolerance — the gross-error outliers.
bool isAtwaterConsistent(MealNutrimentsEntity nutriments) {
  final error = atwaterEnergyRelativeError(nutriments);
  return error == null || error <= atwaterEnergyTolerance;
}
