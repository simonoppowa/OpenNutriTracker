
import 'package:equatable/equatable.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_portion_entity.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/app_locale.dart';
import 'package:opennutritracker/core/utils/supported_language.dart';
import 'package:opennutritracker/core/utils/web_url.dart';
import 'package:opennutritracker/features/add_meal/data/dto/fdc/fdc_const.dart';
import 'package:opennutritracker/features/add_meal/data/dto/fdc/fdc_food_dto.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_food_dto.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_product_dto.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/util/backend_title.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

/// A number immediately followed by a metric mass or volume unit, as it
/// appears inside an Open Food Facts `serving_size` string.
final _servingSizeMetric = RegExp(
  r'(\d+(?:[.,]\d+)?)\s*(?:g|ml)\b',
  caseSensitive: false,
);

class MealEntity extends Equatable {
  static const liquidUnits = {'ml', 'l', 'dl', 'cl', 'fl oz', 'fl.oz'};
  static const solidUnits = {'kg', 'g', 'mg', 'µg', 'oz'};

  final String? code;
  final String? name;

  final String? brands;

  final String? thumbnailImageUrl;
  final String? mainImageUrl;

  final String? url;

  final String? mealQuantity;
  final String? mealUnit;

  /// What one serving weighs, or null. Never 0, negative, NaN or infinite:
  /// Open Food Facts has 0 on some products, and "1 serving" of those was
  /// logged as 0 g and 0 kcal. The constructor drops such a value, so that
  /// one in a stored row counts as no serving too.
  final double? servingQuantity;
  final String? servingUnit;
  final String? servingSize;

  // Issue #158: many OFF products carry serving data (servingQuantity or
  // servingSize) but no overall package `quantity`, which left `servingUnit`
  // null and made the meal-detail dropdown default to 100 g/ml on every
  // scan. Treat a product as having serving values when either side of the
  // OFF data is present — the dropdown text in `_getServingDropdownItem`
  // already falls back to `servingSize` when `servingUnit` is missing.
  //
  // A text that weighs nothing ("0 g") is no serving either.
  bool get hasServingValues =>
      servingQuantity != null ||
      servingSize != null && (_servingSizeWeight ?? 1) > 0;

  /// A number of grams or millilitres per serving, or null when the record
  /// carries none that can be scaled.
  ///
  /// [servingQuantity] is Open Food Facts' parsed numeric, and it is often
  /// absent while `serving_size` carries the same figure as text — "30 g",
  /// "2 Tbsp (32 g)", "1 slice (25g)". Reading it back matters because
  /// [hasServingValues] is true for those records while nothing can scale
  /// them: the meal-detail screen defaulted them to "1 serving" and logged
  /// one *gram* (#629).
  ///
  /// The last `g`/`ml` figure wins, so a parenthesised metric equivalent
  /// beats the imperial measure in front of it ("12 oz (355 ml)" is 355).
  /// A serving with no metric figure at all — "1 egg" — yields null, and
  /// the caller falls back to a weight the user can see.
  double? get scalableServingQuantity => servingQuantity ?? servingSizeFigure;

  /// The grams or millilitres [servingSize] states in words, or null when it
  /// states none. Not always [servingQuantity]: editing a food's serving
  /// changes the number and leaves the text.
  double? get servingSizeFigure {
    final weight = _servingSizeWeight;
    return weight != null && weight > 0 && weight.isFinite ? weight : null;
  }

  /// The weight written in [servingSize], 0 included.
  double? get _servingSizeWeight {
    final text = servingSize;
    if (text == null) return null;
    final matches = _servingSizeMetric.allMatches(text);
    if (matches.isEmpty) return null;
    return double.tryParse(matches.last.group(1)!.replaceAll(',', '.'));
  }

  final MealSourceEntity source;

  /// Backend food_source.code ('fdc_sr_legacy', 'bls', 'indb'...) for
  /// meals from the Supabase backend, null for OFF/custom/recipe meals
  /// and legacy cached entries. A custom meal corrected from a backend food
  /// keeps it, see [creditedSource]. Persisted so the UI can name the actual
  /// database a food came from (see SPConst.foodSourceDisplayNames) even
  /// though [source] groups them all under [MealSourceEntity.fdc].
  final String? backendSource;

  /// True when [name] is an unreviewed machine translation from the
  /// backend's food_translation table. The meal detail page shows a small
  /// disclosure hint under the title for these.
  final bool machineTranslatedName;

  /// True when [servingSize] holds a translation a human has verified, rather
  /// than the English text every food record carries.
  ///
  /// Needed because the two are indistinguishable by inspection: "1 Scheibe"
  /// and "1 slice" are both just strings on the entity, and showing the
  /// second one to a German reader is the defect #966 had to gate against.
  /// Only [withServingLabel] sets it, so it is false everywhere a label did
  /// not come from the backend's verified set — including every meal read
  /// back from the database, which stores no such provenance.
  final bool servingSizeIsLocalized;

  /// Every way this food can be counted, in the backend's order, so the first
  /// is the portion `food_summary` picked and a picker opens where the app
  /// already stood.
  ///
  /// Empty for everything that is not a fresh backend search result — Open
  /// Food Facts, custom meals, anything read back from the database — and the
  /// row then behaves exactly as it did before portions existed.
  final List<MealPortionEntity> portions;

  /// True when [portions] is empty because the lookup that fills it could
  /// not be made — not because the backend has none for this food.
  ///
  /// The two look the same on the entity and mean opposite things to the
  /// resolver, which takes 0.15 off a backend record with no portion
  /// (`_noPortionsPenalty` in `resolver_relevance.dart`): a food the backend
  /// has no portion for cannot scale the amount the resolver logs, and the
  /// penalty is right; a page whose portion lookup failed in transit tells
  /// nothing about any food on it, and the penalty would report a search
  /// that succeeded as a guess (#1170 review). Only `ProductsRepository`
  /// sets this, through [withPortionsUnavailable], on the entities of a
  /// page whose lookup answered null.
  ///
  /// Never persisted: `MealDBO` has no column for it, as it has none for
  /// [portions], so a copy read back from the search cache is neither
  /// flagged nor portioned and the resolver penalises it as it always has.
  /// That is deliberate. The cache cannot say whether the backend has a
  /// portion for the row — it never stored one — and a cached copy cannot
  /// scale an amount whatever the backend holds, which is what the penalty
  /// measures; when this search's page did return the row, the fresh
  /// entity, flag or portions and all, stands in the cached copy's slot
  /// (`SearchProductsUseCase._freshest`). What is left penalised is a row
  /// the page did not return, and that is the gap `noPortionsPenalty`'s
  /// comment already records.
  final bool portionsUnavailable;

  /// True when [name] is a backend name in another language than the app's,
  /// shown because the query matched it: `糯米饭` in an English app, or an
  /// English name in a Turkish one (#1712).
  ///
  /// The search cache then keeps the name it already has for the food, and
  /// `scoreMealRelevance` lets a name in the app's language go first. Never
  /// persisted, as [portionsUnavailable] is not.
  final bool nameIsForeign;

  /// Relative path to a user-attached photo, or null if none is set:
  /// `meal_images/<code>.webp` for a custom meal, `recipe_images/<id>.webp`
  /// for a recipe-derived meal (the recipe's own photo, #675). Resolved
  /// against the documents directory at render time by `UserImage`. Always
  /// null for OFF / FDC meals, which carry remote URLs in
  /// `thumbnailImageUrl` / `mainImageUrl` instead.
  final String? localImagePath;

  final MealNutrimentsEntity nutriments;

  /// Whether this meal carries the full product record (serving fields and
  /// micronutrients). Open Food Facts text search now comes from the
  /// Search-a-licious index, which only returns a thin projection
  /// (`detailed == false`); opening such a result hydrates it to the full
  /// record via the v2 product endpoint (`detailed == true`). Barcode scans
  /// and FDC/custom meals are always full. See [hasServingValues] and the
  /// hydration step in MealDetailBloc.
  final bool detailed;

  /// True for a Quick Add entry saved without a weight (#705): its
  /// [nutriments] are the totals the user typed, stored per 100 g/ml so an
  /// intake of [fixedTotalsBasis] adds up to exactly those totals. There is
  /// no real weight behind it, so the logged entry hides the synthetic
  /// 100 g/ml and its amount cannot be changed (see
  /// `IntakeEntity.hasFixedTotals`).
  ///
  /// False for everything else, including every Quick Add stored before the
  /// flag existed: those cannot be told apart from a custom meal logged at
  /// 100 g, so they keep the 100 g/ml they have always shown.
  final bool fixedTotals;

  /// The amount a [fixedTotals] meal is logged at.
  static const double fixedTotalsBasis = 100;

  /// Whether Open Food Facts can be asked for this meal again: it came from
  /// there and has a barcode.
  bool get hasOffBarcode =>
      source == MealSourceEntity.off && (code ?? '').isNotEmpty;

  /// True when a model estimated the numbers, which every screen that shows
  /// the food has to say (#1640).
  bool get isAiEstimate => source == MealSourceEntity.aiEstimate;

  /// An AI estimate of so many pieces or servings, whose weight nobody
  /// stated (#1640): the estimates among [isCountedInServings], which is what
  /// decides how such a food is offered and shown.
  bool get isCountedEstimate =>
      isAiEstimate &&
      servingQuantity == countedServing &&
      mealUnit == _countedEstimateUnit;

  /// Both units of a counted estimate.
  static const _countedEstimateUnit = 'gml';

  /// The database to credit on the food's page. A food corrected and saved is
  /// the user's own ([MealSourceEntity.custom]), but the rest of its record
  /// still comes from that database, whose licence asks for the credit. Only
  /// such a food has a [backendSource] or a [url]; one made from scratch or
  /// imported has neither.
  MealSourceEntity get creditedSource {
    if (source != MealSourceEntity.custom) return source;
    if (backendSource != null) return MealSourceEntity.fdc;
    final host = Uri.tryParse(url ?? '')?.host ?? '';
    if (host.isEmpty) return source;
    return host.endsWith('openfoodfacts.org')
        ? MealSourceEntity.off
        : MealSourceEntity.fdc;
  }

  bool get isLiquid => liquidUnits.contains(mealUnit);

  bool get isSolid => solidUnits.contains(mealUnit);

  /// What one serving of a food counted in servings takes in the per-100
  /// basis everything is stored in. A placeholder, not a weight.
  static const countedServing = 100.0;

  /// The [servingUnit] that marks a food counted in servings.
  static const countedServingUnit = 'serving';

  /// True for a custom food saved without the weight of a serving (#1751)
  /// and for a counted AI estimate ([isCountedEstimate]).
  /// Its [nutriments] are the totals of one serving, stored as if that
  /// serving were [countedServing] g/ml, so it is offered and shown in
  /// servings only: that 100 would read as a weight the app does not know.
  ///
  /// Kept in the fields a meal already had, so nothing stored before can be
  /// one: the form wrote the food's own g, ml or g/ml as [servingUnit], and
  /// the JSON import, which takes any unit, wrote the same one as [mealUnit].
  bool get isCountedInServings =>
      isCountedEstimate ||
      servingUnit == countedServingUnit &&
          servingQuantity == countedServing &&
          mealUnit == _countedMealUnit;

  /// The generic unit, as for any food that is neither a solid nor a liquid.
  static const _countedMealUnit = 'g/ml';

  /// The values logging this food needs that it lacks; empty when it can
  /// be logged.
  ///
  /// Energy is always needed. Carbs, fat and protein are needed only from a
  /// database food, where a gap is missing data the user should see (#1474).
  /// A food the user made (a Quick Add entry, a custom meal) is stored as it
  /// was entered, and a macro left out there is unknown: logging it again
  /// keeps it unknown, as the first log did, rather than refusing it (#1295).
  List<RequiredNutrient> get missingRequiredNutrients {
    final n = nutriments;
    final macrosOptional = source == MealSourceEntity.custom;
    return [
      if (n.energyKcal100 == null) RequiredNutrient.energy,
      if (!macrosOptional) ...[
        if (n.carbohydrates100 == null) RequiredNutrient.carbohydrates,
        if (n.fat100 == null) RequiredNutrient.fat,
        if (n.proteins100 == null) RequiredNutrient.protein,
      ],
    ];
  }

  /// The text the search scorers match this meal on: for a backend record
  /// the [name] up to its first comma — "Egg" for "Egg, whole, raw" — and
  /// for everything else the name itself. What follows the comma is
  /// [scoringQualifiers], which the scorers read only where the query
  /// names one.
  ///
  /// [name] is both what the row shows and what the scorers read, so when
  /// #1164 changed backend records to show their full description it
  /// changed their scoring with it, and the resolver's soft Dice charges
  /// every extra token: on `egg`, "Egg, creamed" (two tokens) beat "Egg,
  /// whole, raw" (three) and "Egg, whole, boiled or poached" (five), so the
  /// tie-break that was to pick among the family was never reached; on
  /// `rice`, "Bread, rice" and "Chips, rice" outscored "Rice, cooked,
  /// NFS"; and `eggs` → "Egg, whole, raw" fell to 0.375, under the
  /// resolver's confidence floor. Scoring the title puts the siblings back
  /// on equal terms — every "Egg" scores 1.0 on `egg` — and the display
  /// change stays a display change.
  ///
  /// The derivation is `deriveTitle` in `backend_title.dart`, shared with
  /// the data source's truncation so that the twenty rows it keeps and the
  /// one the resolver picks are scored on the same text (#1170; what that
  /// does and does not guarantee is at `rankAndTruncateFoodsByName`); that
  /// file says why the title is derived from the name rather than carried
  /// from the backend's `short_title` column, and why nothing is persisted
  /// for it — a copy read back from the search cache derives the same
  /// title from the same name.
  ///
  /// Backend records only. The comma convention is FDC's and BLS's — the
  /// family first, the qualifiers after — and nothing else the app scores
  /// follows it: an Open Food Facts product name is whatever the label
  /// says, and custom meals and recipes are the user's own words, so all
  /// of those score on the whole name as they always have.
  String? get scoringName {
    final text = name;
    if (text == null || source != MealSourceEntity.fdc) return text;
    return deriveTitle(text);
  }

  /// What follows the title in a backend record's [name] — "whole, raw"
  /// for "Egg, whole, raw" — and null for everything else: a meal from any
  /// other source, a backend name with no comma, or nothing after it.
  ///
  /// The scorers read these the opposite way from the title. The title is
  /// scored whole, so a qualifier the query does not mention costs its
  /// record nothing — that is what puts a family of siblings on equal
  /// terms on `egg`. A qualifier the query *does* mention joins the scored
  /// text, so `dried apple` scores "Apple, dried" as a record called
  /// "Apple dried" and its siblings as "Apple": 1.0 against 0.667. Scored
  /// on the title alone, the three tied at 0.667 and the tie-break logged
  /// the everyday form — the qualifier the user typed was the one thing
  /// the scorers could not see (#1164 review). Which mention counts: the
  /// resolver and the data source's cut name a qualifier by soft prefix,
  /// one rule for both (`namedQualifiers` in `soft_text_score.dart`); the
  /// Food tab's `scoreMealRelevance` by the exact token, as it matches
  /// every token.
  String? get scoringQualifiers {
    final text = name;
    if (text == null || source != MealSourceEntity.fdc) return null;
    return deriveQualifiers(text);
  }

  const MealEntity({
    required this.code,
    required this.name,
    this.brands,
    this.thumbnailImageUrl,
    this.mainImageUrl,
    required this.url,
    required this.mealQuantity,
    required this.mealUnit,
    required double? servingQuantity,
    required this.servingUnit,
    required this.servingSize,
    required this.nutriments,
    required this.source,
    this.backendSource,
    this.machineTranslatedName = false,
    this.servingSizeIsLocalized = false,
    this.portions = const [],
    this.portionsUnavailable = false,
    this.nameIsForeign = false,
    this.localImagePath,
    this.detailed = false,
    this.fixedTotals = false,
  }) : servingQuantity =
           servingQuantity != null &&
               servingQuantity > 0 &&
               servingQuantity < double.infinity
           ? servingQuantity
           : null;

  /// The same meal with a verified translation in place of the English
  /// serving label.
  ///
  /// Deliberately narrow: it replaces the text and records where it came
  /// from, and touches nothing else. [servingQuantity] in particular stays
  /// as it was, because the backend picks the label and the gram weight from
  /// the same portion row — swapping one without the other is how "1 slice"
  /// ends up beside 240 g.
  MealEntity withServingLabel(String label) => MealEntity(
    code: code,
    name: name,
    brands: brands,
    thumbnailImageUrl: thumbnailImageUrl,
    mainImageUrl: mainImageUrl,
    url: url,
    mealQuantity: mealQuantity,
    mealUnit: mealUnit,
    servingQuantity: servingQuantity,
    servingUnit: servingUnit,
    servingSize: label,
    nutriments: nutriments,
    source: source,
    backendSource: backendSource,
    machineTranslatedName: machineTranslatedName,
    servingSizeIsLocalized: true,
    portions: portions,
    portionsUnavailable: portionsUnavailable,
    nameIsForeign: nameIsForeign,
    localImagePath: localImagePath,
    detailed: detailed,
    fixedTotals: fixedTotals,
  );

  /// The same meal under [newCode]; nothing else moves.
  MealEntity withCode(String newCode) => MealEntity(
    code: newCode,
    name: name,
    brands: brands,
    thumbnailImageUrl: thumbnailImageUrl,
    mainImageUrl: mainImageUrl,
    url: url,
    mealQuantity: mealQuantity,
    mealUnit: mealUnit,
    servingQuantity: servingQuantity,
    servingUnit: servingUnit,
    servingSize: servingSize,
    nutriments: nutriments,
    source: source,
    backendSource: backendSource,
    machineTranslatedName: machineTranslatedName,
    servingSizeIsLocalized: servingSizeIsLocalized,
    portions: portions,
    portionsUnavailable: portionsUnavailable,
    localImagePath: localImagePath,
    detailed: detailed,
  );

  /// The same meal knowing every portion it can be counted in.
  ///
  /// Separate from [withServingLabel] because the two arrive from different
  /// calls and either can be absent: a food may have a verified default label
  /// and no picker-worthy list, or several portions and no translation.
  MealEntity withPortions(List<MealPortionEntity> found) => MealEntity(
    code: code,
    name: name,
    brands: brands,
    thumbnailImageUrl: thumbnailImageUrl,
    mainImageUrl: mainImageUrl,
    url: url,
    mealQuantity: mealQuantity,
    mealUnit: mealUnit,
    servingQuantity: servingQuantity,
    servingUnit: servingUnit,
    servingSize: servingSize,
    nutriments: nutriments,
    source: source,
    backendSource: backendSource,
    machineTranslatedName: machineTranslatedName,
    servingSizeIsLocalized: servingSizeIsLocalized,
    portions: found,
    portionsUnavailable: portionsUnavailable,
    nameIsForeign: nameIsForeign,
    localImagePath: localImagePath,
    detailed: detailed,
    fixedTotals: fixedTotals,
  );

  /// The same meal, recording that its portions could not be looked up.
  ///
  /// [portions] stays as it is — empty, on the one path that calls this —
  /// and nothing else moves; see [portionsUnavailable] for what the flag
  /// changes and where it is read.
  MealEntity withPortionsUnavailable() => MealEntity(
    code: code,
    name: name,
    brands: brands,
    thumbnailImageUrl: thumbnailImageUrl,
    mainImageUrl: mainImageUrl,
    url: url,
    mealQuantity: mealQuantity,
    mealUnit: mealUnit,
    servingQuantity: servingQuantity,
    servingUnit: servingUnit,
    servingSize: servingSize,
    nutriments: nutriments,
    source: source,
    backendSource: backendSource,
    machineTranslatedName: machineTranslatedName,
    servingSizeIsLocalized: servingSizeIsLocalized,
    portions: portions,
    portionsUnavailable: true,
    nameIsForeign: nameIsForeign,
    localImagePath: localImagePath,
    detailed: detailed,
    fixedTotals: fixedTotals,
  );

  /// The same meal marked as [isCountedInServings], with [nutriments] taken
  /// as the totals of one serving. The only place that writes the mark. A
  /// size goes, because it would be a weight again. An AI estimate keeps the
  /// units of its own kind.
  MealEntity asCountedInServings() => MealEntity(
    code: code,
    name: name,
    brands: brands,
    thumbnailImageUrl: thumbnailImageUrl,
    mainImageUrl: mainImageUrl,
    url: url,
    mealQuantity: null,
    mealUnit: isAiEstimate ? _countedEstimateUnit : _countedMealUnit,
    servingQuantity: countedServing,
    servingUnit: isAiEstimate ? _countedEstimateUnit : countedServingUnit,
    servingSize: null,
    nutriments: nutriments,
    source: source,
    backendSource: backendSource,
    machineTranslatedName: machineTranslatedName,
    servingSizeIsLocalized: servingSizeIsLocalized,
    portions: portions,
    portionsUnavailable: portionsUnavailable,
    localImagePath: localImagePath,
    detailed: detailed,
  );

  /// The same meal under [newName]; nothing else moves.
  MealEntity withName(String? newName) => MealEntity(
    code: code,
    name: newName,
    brands: brands,
    thumbnailImageUrl: thumbnailImageUrl,
    mainImageUrl: mainImageUrl,
    url: url,
    mealQuantity: mealQuantity,
    mealUnit: mealUnit,
    servingQuantity: servingQuantity,
    servingUnit: servingUnit,
    servingSize: servingSize,
    nutriments: nutriments,
    source: source,
    backendSource: backendSource,
    machineTranslatedName: machineTranslatedName,
    servingSizeIsLocalized: servingSizeIsLocalized,
    portions: portions,
    portionsUnavailable: portionsUnavailable,
    nameIsForeign: nameIsForeign,
    localImagePath: localImagePath,
    detailed: detailed,
    fixedTotals: fixedTotals,
  );

  /// A new custom meal. [code] seeds a known barcode, e.g. one a scan did
  /// not find; without it the meal gets an internal id.
  factory MealEntity.empty({String? code}) => MealEntity(
    code: code ?? IdGenerator.getUniqueID(),
    name: null,
    url: null,
    mealQuantity: null,
    mealUnit: 'gml',
    servingQuantity: null,
    servingUnit: 'gml',
    servingSize: '',
    nutriments: MealNutrimentsEntity.empty(),
    source: MealSourceEntity.custom,
  );

  factory MealEntity.fromMealDBO(MealDBO mealDBO) => MealEntity(
    code: mealDBO.code,
    name: mealDBO.name,
    brands: withoutBrandLanguagePrefix(mealDBO.brands),
    thumbnailImageUrl: mealDBO.thumbnailImageUrl,
    mainImageUrl: mealDBO.mainImageUrl,
    url: normalizeWebUrl(mealDBO.url),
    mealQuantity: mealDBO.mealQuantity,
    mealUnit: mealDBO.mealUnit,
    servingQuantity: mealDBO.servingQuantity,
    servingUnit: mealDBO.servingUnit,
    servingSize: mealDBO.servingSize,
    nutriments: MealNutrimentsEntity.fromMealNutrimentsDBO(mealDBO.nutriments),
    source: MealSourceEntity.fromMealSourceDBO(mealDBO.source),
    backendSource: mealDBO.backendSource,
    machineTranslatedName: mealDBO.machineTranslatedName ?? false,
    localImagePath: mealDBO.localImagePath,
    detailed: mealDBO.detailed ?? false,
    fixedTotals: mealDBO.fixedTotals ?? false,
  );

  /// [detailed] is true for full-product responses (the v2 barcode endpoint),
  /// false for the thin Search-a-licious text-search projection.
  ///
  /// [knownName] is the name the meal already carries when this record
  /// replaces it; it stands in when the product has no name in the app's
  /// language (see [OFFProductDTO.getLocaleName]).
  factory MealEntity.fromOFFProduct(
    OFFProductDTO offProduct, {
    bool detailed = false,
    String? knownName,
  }) {
    // Unit precedence: OFF's normalised serving unit, then the unit parsed
    // from the serving_size text ("30 g"), then the package quantity string.
    // Serving data beats the package because it describes how the product
    // is actually consumed — and package quantity is missing often enough
    // that deriving from it alone left the unit null ("N/A" in the meal
    // detail's unit dropdown). A text without a unit ("1 can") says nothing,
    // so grams are assumed only once neither text names one (#1755).
    final unit =
        _normalizeOffUnit(offProduct.serving_quantity_unit) ??
        _tryGetUnit(offProduct.serving_size) ??
        _tryGetUnit(offProduct.quantity) ??
        (offProduct.serving_size != null || offProduct.quantity != null
            ? 'g'
            : null);
    return MealEntity(
      code: offProduct.code,
      name: offProduct.getLocaleName(
        SupportedLanguage.fromCode(AppLocale.localeName),
        knownName: knownName,
      ),
      brands: offProduct.brands,
      thumbnailImageUrl: offProduct.image_front_thumb_url,
      mainImageUrl: offProduct.image_front_url,
      url: normalizeWebUrl(offProduct.url),
      // Left out when the package is measured in the other kind of unit: a
      // litre of oil with a serving in grams is not 1000 g (#1755).
      mealQuantity:
          _measuredOnlyIn(unit == 'g' ? 'ml' : 'g', offProduct.quantity)
          ? null
          : offProduct.product_quantity?.toString().withDotDecimal(),
      mealUnit: unit,
      servingQuantity: _tryQuantityCast(offProduct.serving_quantity),
      servingUnit: unit,
      servingSize: offProduct.serving_size,
      nutriments: MealNutrimentsEntity.fromOffNutriments(offProduct.nutriments),
      source: MealSourceEntity.off,
      detailed: detailed,
    );
  }

  /// Maps OFF's serving_quantity_unit to the app's g/ml entry units.
  /// Usually already 'g' or 'ml'; the volume variants collapse to ml and
  /// anything unrecognised returns null so the next fallback can try.
  static String? _normalizeOffUnit(String? rawUnit) {
    switch (rawUnit?.trim().toLowerCase()) {
      case 'g':
        return 'g';
      case 'ml':
      case 'cl':
      case 'dl':
      case 'l':
        return 'ml';
      default:
        return null;
    }
  }

  factory MealEntity.fromFDCFood(FDCFoodDTO fdcFood) {
    final fdcId = fdcFood.fdcId?.toInt().toString();

    return MealEntity(
      code: fdcId,
      name: fdcFood.description,
      brands: fdcFood.brandName,
      url: normalizeWebUrl(FDCConst.getFoodDetailUrlString(fdcId)),
      mealQuantity: fdcFood.packageWeight,
      mealUnit: fdcFood.servingSizeUnit,
      servingQuantity: fdcFood.servingSize,
      servingUnit: fdcFood.servingSizeUnit,
      servingSize: fdcFood.servingSizeUnit,
      nutriments: MealNutrimentsEntity.fromFDCNutriments(fdcFood.foodNutrients),
      source: MealSourceEntity.fdc,
    );
  }

  factory MealEntity.fromSpFood(SpFoodDTO foodItem) {
    final defaultUnit = _spDefaultUnit(foodItem);
    return MealEntity(
      code: foodItem.foodId?.toString(),
      name: foodItem.displayName,
      brands: foodItem.brands,
      // Only USDA FDC foods have a public detail page to link to; foods
      // from the other backend sources (BLS, INDB, TBCA...) link nowhere.
      url: foodItem.isFdc
          ? normalizeWebUrl(
              FDCConst.getFoodDetailUrlString(foodItem.sourceCode),
            )
          : null,
      mealQuantity: null,
      mealUnit: defaultUnit,
      servingQuantity: foodItem.servingGramWeight,
      servingUnit: defaultUnit,
      servingSize: _spServingLabel(foodItem),
      nutriments: MealNutrimentsEntity.fromSpFoodSummary(foodItem),
      // All Supabase backend foods keep the fdc source tag: MealSourceDBO
      // is persisted in Hive, so a per-source enum value would need a data
      // migration. `fdc` here means "reference food database" as opposed
      // to OFF/custom; the true origin is carried in [backendSource].
      source: MealSourceEntity.fdc,
      backendSource: foodItem.source,
      machineTranslatedName: foodItem.displayNameIsMachineTranslated,
      nameIsForeign: foodItem.nameIsForeign,
    );
  }

  /// Default entry unit for a backend food. The nutrient basis is per
  /// 100 g everywhere, but beverages are naturally measured in
  /// millilitres: BLS encodes its food group in the first letter of the
  /// source code, and groups N (alkoholfreie Getränke) and P (alkoholische
  /// Getränke) are drinks. Everything else — and every non-BLS source,
  /// which carries no such classification — defaults to grams rather than
  /// the old 'g/ml' placeholder, which the meal detail rendered as "N/A".
  static String _spDefaultUnit(SpFoodDTO foodItem) {
    final sourceCode = foodItem.sourceCode;
    if (foodItem.source == SPConst.blsSourceCode &&
        sourceCode != null &&
        sourceCode.isNotEmpty &&
        SPConst.blsBeverageGroups.contains(sourceCode[0].toUpperCase())) {
      return 'ml';
    }
    return 'g';
  }

  /// Matches an explicit weight/volume figure ("38 g", "240ml") so labels
  /// that already state one don't get a second appended.
  static final _containsWeightFigure = RegExp(
    r'\d\s*(g|kg|ml|l|oz)\b',
    caseSensitive: false,
  );

  /// Human-readable default-serving label in the style of the FDC website
  /// ("1 slice (38 g)", "1 cup, sliced (240 g)"), falling back to the
  /// serving weight in grams when the portion has no description at all.
  static String? _spServingLabel(SpFoodDTO foodItem) {
    final gramWeight = foodItem.servingGramWeight;

    final description = foodItem.servingSize;
    if (description != null) {
      // Backend-provided household measure ("1 slice", "1 cup, sliced").
      // Append the portion's weight unless the text already states one.
      if (gramWeight != null && !_containsWeightFigure.hasMatch(description)) {
        return '$description (${_formatAmount(gramWeight)} g)';
      }
      return description;
    }

    final quantity = foodItem.servingQuantity;
    // FDC's measure_unit 9999 is literally named 'undetermined'. The
    // food_summary view maps it to 'portion' since schema v2.1; keep the
    // same mapping here for backends that haven't refreshed the view yet.
    final unit = foodItem.servingUnit == 'undetermined'
        ? 'portion'
        : foodItem.servingUnit;
    if (quantity != null && unit != null) {
      final label = '${_formatAmount(quantity)} $unit';
      // A count-based unit ("1 portion", "2 slices") says nothing about
      // how much food that actually is — append the portion's weight so
      // the user can judge it. Weight/volume units already do.
      final isWeightOrVolume =
          solidUnits.contains(unit) || liquidUnits.contains(unit);
      if (!isWeightOrVolume && gramWeight != null) {
        return '$label (${_formatAmount(gramWeight)} g)';
      }
      return label;
    }
    if (gramWeight != null) return '${_formatAmount(gramWeight)} g';
    return null;
  }

  static String _formatAmount(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toString();

  /// Value returned from OFF can either be String, int or double.
  /// Try casting it to a double value for calculation
  static double? _tryQuantityCast(dynamic value) {
    double? parsedValue;

    if (value == null) {
      parsedValue = null;
    } else if (value is double) {
      parsedValue = value;
    } else if (value is int) {
      parsedValue = value.toDouble();
    } else if (value is String) {
      value.replaceAll(RegExp("mg|g|kg|ml|cl|l| "), ""); // TODO extract
      final doubleParsed =
          double.tryParse(value) ?? int.tryParse(value)?.toDouble();
      parsedValue = doubleParsed;
    }
    return parsedValue;
  }

  /// Unit can either be 100g or 100ml. Looks for a number immediately
  /// followed by a recognised weight/volume unit token (e.g. "38 g" in
  /// "1 slice (38 g)") rather than scanning the whole string for the letter
  /// "l" — free-text serving descriptions like "1 slice", "1 roll", "1 bowl"
  /// or "1 fillet" all contain an "l" and would otherwise be misclassified
  /// as liquid. When several tokens are present (e.g. a household measure
  /// followed by its gram equivalent in parentheses) the last one wins, as
  /// it's usually the precise weight/volume. Null when it names no unit.
  static String? _tryGetUnit(String? quantityString) =>
      _unitsIn(quantityString).lastOrNull;

  /// Whether [quantityString] names a unit, and none but [unit].
  static bool _measuredOnlyIn(String unit, String? quantityString) {
    final units = _unitsIn(quantityString);
    return units.isNotEmpty && units.every((u) => u == unit);
  }

  /// Every weight or volume in [quantityString], as 'g' or 'ml'.
  static List<String> _unitsIn(String? quantityString) => [
    for (final match in RegExp(
      r'\b(?:mg|kg|ml|cl|dl|l|g|fl\.?\s*oz)\b',
      caseSensitive: false,
    ).allMatches((quantityString ?? '').replaceAll(RegExp(r'\d'), '')))
      const {'mg', 'kg', 'g'}.contains(match.group(0)!.toLowerCase())
          ? 'g'
          : 'ml',
  ];

  @override
  List<Object?> get props => [code, name];
}

/// A value a food needs before it can be logged; see
/// [MealEntity.missingRequiredNutrients].
enum RequiredNutrient { energy, carbohydrates, fat, protein }

enum MealSourceEntity {
  unknown,
  custom,
  off,
  fdc,
  recipe,

  /// Energy and macros a model estimated, accepted by the user, for a food
  /// no database had (#1640). The only source whose numbers come from a
  /// model, so everything that shows or passes on such a food says so.
  aiEstimate;

  factory MealSourceEntity.fromMealSourceDBO(MealSourceDBO mealSourceDBO) {
    MealSourceEntity mealSourceEntity;
    switch (mealSourceDBO) {
      case MealSourceDBO.unknown:
        mealSourceEntity = MealSourceEntity.unknown;
        break;
      case MealSourceDBO.custom:
        mealSourceEntity = MealSourceEntity.custom;
        break;
      case MealSourceDBO.off:
        mealSourceEntity = MealSourceEntity.off;
        break;
      case MealSourceDBO.fdc:
        mealSourceEntity = MealSourceEntity.fdc;
        break;
      case MealSourceDBO.recipe:
        mealSourceEntity = MealSourceEntity.recipe;
        break;
      case MealSourceDBO.aiEstimate:
        mealSourceEntity = MealSourceEntity.aiEstimate;
        break;
    }
    return mealSourceEntity;
  }
}
