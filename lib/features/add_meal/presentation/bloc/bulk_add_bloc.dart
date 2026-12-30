import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_photo_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/estimate_missed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_photo_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_text_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/pick_resolved_matches_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/estimated_meal.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/add_meal/util/portion_match.dart';
import 'package:opennutritracker/features/add_meal/util/portion_unit.dart';
import 'package:opennutritracker/features/add_meal/util/recipe_count.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/util/meal_quantity_converter.dart';

part 'bulk_add_event.dart';
part 'bulk_add_state.dart';

/// The shape an amount has to have: no scientific notation, no sign, at most
/// two decimals. The same shape the manual-entry quantity field enforces
/// (`meal_detail_bottom_sheet.dart`), so the bulk path accepts exactly what
/// manual entry does.
///
/// Kept here rather than on the screen because three things have to agree
/// about it and only one of them is a widget: the field's input formatter
/// (`CustomTextInputFormatter.doubleAsTyped`), [BulkAddBloc._amountText] —
/// which rounds every prefilled amount to satisfy it — and
/// [BulkAddRow.quantityError], which reports what fails it.
final bulkAddQuantityPattern = RegExp(r'^\d+([.,]\d{0,2})?$');

/// Matches the manual-entry upper bound.
const bulkAddMaxQuantity = 10000;

/// Why a row's amount cannot be written, in terms the user can act on.
///
/// The three arrived at the screen as one message naming the field and
/// nothing else, so "0", "99999" and "1.234" all read as `Rice: Quantity`.
/// They are separated here rather than at the render site because the render
/// site would then have to re-derive which of them happened. #1013.
enum BulkAddQuantityError {
  /// Not a number this screen accepts: empty, or carrying more decimals than
  /// the field allows. The one failure the UI never stated a rule for.
  malformed,

  /// Zero or less. Nothing to log.
  tooSmall,

  /// Above [bulkAddMaxQuantity].
  tooLarge,
}

/// One editable row on the review screen.
///
/// Holds the user's edits separately from what the resolver produced, so
/// re-parsing or picking a different candidate never silently discards a
/// quantity the user typed.
class BulkAddRow extends Equatable {
  final ResolvedMealItem resolved;

  /// Index into [ResolvedMealItem.candidates], possibly changed by the user
  /// via the candidate picker.
  final int selectedIndex;

  /// As typed. Kept as text rather than a double so the field can hold an
  /// in-progress value ("1," / "") without the row deciding it is invalid
  /// mid-keystroke — validation happens on submit.
  final String amountText;
  final String unit;

  /// Rows the user chose to leave out. Skipped rather than removed, so the
  /// decision stays visible and reversible until the batch is logged.
  final bool skipped;

  /// Set once the user picks a unit from the dropdown themselves, which
  /// settles [amountNeedsCheck] — they have made the call it was asking for.
  final bool unitChosenByUser;

  /// Set once the user types in the amount field.
  final bool amountEditedByUser;

  /// True when the batch this row belongs to was read off a photograph.
  ///
  /// Copied from [BulkAddLoadedState.source] when the row is built, because
  /// two flags on the row read it: a photo-path portion miss stays quiet
  /// ([portionKeyMissed]), and [servingIsAssumed] ignores the size word and
  /// judges the count alone. The state already tells the user a machine
  /// identified the food from a picture, with a banner over every row; a
  /// second marker for the size would draw the eye to the smaller of the two
  /// judgements. #1159.
  final bool fromPhoto;

  /// Set when the user types an amount or picks a unit, and cleared when
  /// they pick a different food: what they settled was how much one serving
  /// of the food on the row was. Only [servingIsAssumed] asks. Separate from
  /// [isPristine], which keeps what they typed across that change.
  final bool servingSettled;

  /// The food [unit] belongs to when the row's own food does not have that
  /// unit, null otherwise.
  ///
  /// "3 large" typed on one food says nothing about another that has no
  /// "large", so the row is held back ([amountNeedsCheck]) until the user
  /// picks a unit, or a food that has it.
  final MealEntity? unitFood;

  /// What the model estimated for a row no database matched, for the amount
  /// in `resolved.parsed`. An offer until the user takes it, which is when
  /// [meal] becomes a food made from it; kept afterwards so it can still be
  /// edited.
  final MealEstimate? estimate;

  /// True while the model is being asked for [estimate].
  final bool estimatePending;

  /// The row as it was before the user put a searched food in it, so that a
  /// wrong pick can be taken back. Null on every other row.
  final BulkAddRow? beforeReplace;

  /// True once the row's food is an estimate the user accepted.
  bool get usesEstimate => meal?.isAiEstimate ?? false;

  /// True while the amount and unit are still what the bloc derived, so
  /// re-deriving them against a newly picked candidate cannot overwrite
  /// anything the user typed or chose.
  bool get isPristine => !unitChosenByUser && !amountEditedByUser;

  const BulkAddRow({
    required this.resolved,
    required this.selectedIndex,
    required this.amountText,
    required this.unit,
    this.skipped = false,
    this.unitChosenByUser = false,
    this.amountEditedByUser = false,
    this.fromPhoto = false,
    this.servingSettled = false,
    this.unitFood,
    this.estimate,
    this.estimatePending = false,
    this.beforeReplace,
  });

  bool get isResolved => resolved.isResolved;

  /// True when a match was found but is weak enough to show a caution.
  /// Only meaningful for the resolver's own first choice — once the user
  /// picks a candidate themselves, the machine's doubt is no longer
  /// relevant and the flag clears.
  bool get isLowConfidence =>
      resolved.isLowConfidence && selectedIndex == resolved.selectedIndex;

  MealEntity? get meal =>
      isResolved ? resolved.candidates[selectedIndex] : null;

  /// The values the matched food needs to be logged and does not have.
  /// Logged anyway, each would count as 0.
  List<RequiredNutrient> get missingNutrients =>
      meal?.missingRequiredNutrients ?? const [];

  /// The row's amount cannot be trusted to mean what the user typed, for
  /// any of five reasons.
  ///
  /// **The number is a weight or volume the typed line does not confirm**
  /// ([ParsedMealItem.unitUnconfirmed]), whatever the food can count: `two
  /// kg potatoes` is not 2 servings (#1759).
  ///
  /// **No unit was stated** and the matched food has no scalable serving, so
  /// there is nothing for the "2" in `2 eggs` to count (#622).
  ///
  /// **A unit was stated but this food cannot honour it**, so
  /// [effectiveUnit] quietly substituted another. A model answers "three
  /// slices of bread" as `3 serving`; against a record with no scalable
  /// serving that becomes 3 g/ml, and looking only for a *missing* unit
  /// would let it through unmarked.
  ///
  /// **A portion was named and this food cannot honour it** —
  /// [portionKeyMissed]. The second case in different clothes: "a handful of
  /// almonds" arrives as `quantity 1, portion "handful"`, nothing matches,
  /// and the bare-count rule logs `1 nut` = 1.2 g as a settled row. The
  /// user's word was discarded and a default took its place looking
  /// settled. Text path only; a photo miss stays quiet (#1159).
  ///
  /// **The amount was given in a unit of another food** ([unitFood]).
  ///
  /// Any way the row is **held back from the batch** until the user
  /// settles it, and marked so the eye lands on the one row needing a
  /// decision rather than on a plausible-looking wrong number.
  ///
  /// Marking alone used to be the whole remedy, and it was not enough. A
  /// device pass typed `zwei Eier und drei Scheiben Brot`, got two flagged
  /// rows reading 2 g/ml and 3 g/ml, and **Save all** wrote both: 11 kcal
  /// for a breakfast. The flag was doing its job and the batch ignored it.
  /// Worse, the control the flag points at cannot always answer — a record
  /// with no portion offers only `g`, `oz`, `g/ml`, so there is no unit on
  /// the dropdown that means *one egg*. A warning pointing at a control that
  /// cannot resolve it, over a button that logs it anyway, is not a warning.
  /// #973.
  ///
  /// Derived rather than stored, so picking a different candidate
  /// re-evaluates it against the food actually selected. A stored flag
  /// survived the switch and could leave a wrong number unflagged.
  ///
  /// [MealEntity.hasServingValues] is deliberately *not* the gate: it is
  /// also true for a record carrying only unparseable `servingSize` text
  /// ("1 egg"), which `convertQuantityToBaseUnit` cannot scale. Only
  /// `servingQuantity` makes a count convertible.
  bool get amountNeedsCheck => unitFood != null || _parsedAmountNeedsCheck;

  bool get _parsedAmountNeedsCheck =>
      !unitChosenByUser &&
      // An unresolved row has no food to count, and already says so. A
      // second complaint about its amount is noise on a row that cannot be
      // logged anyway.
      isResolved &&
      resolved.parsed.quantity != null &&
      (resolved.parsed.unit == null
          // Nothing stated, and nothing for the number to count — or a
          // portion named that the food's own rows do not hold, so the
          // count fell to the default row instead.
          ? resolved.parsed.unitUnconfirmed ||
                meal?.servingQuantity == null ||
                portionKeyMissed ||
                // More servings than a recipe's batch makes. A count the
                // user typed is the one to check: correcting it is how the
                // flag gets settled.
                countExceedsRecipe(meal, _servingsCount)
          // A unit *was* stated but this food cannot honour it, so
          // `effectiveUnit` quietly substituted another. Live probing found
          // a model answering "three slices of bread" as `3 serving`; on a
          // record with no scalable serving that becomes 3 g/ml with no
          // warning, because the old condition only looked at a *missing*
          // unit. A substituted one is just as wrong and less visible.
          : effectiveUnit != unit);

  /// The count [countExceedsRecipe] checks: the amount the user typed once
  /// they edited it (half-typed text falls back), else the parsed count.
  double get _servingsCount {
    final typed = amountEditedByUser
        ? double.tryParse(amountText.trim().replaceAll(',', '.'))
        : null;
    return typed ?? resolved.parsed.quantity!;
  }

  /// True when the model named a portion, this food has portions to choose
  /// from, and neither that word nor the query words is one of them.
  ///
  /// Each conjunct earns its place. **A key was given**: the deterministic
  /// parser never sets one, so a typed "handful" that misses is
  /// indistinguishable from no word and cannot be marked — that asymmetry is
  /// recorded on #1159, not fixed here. **The food has portions**: measured
  /// over 999 live calls, the clause without this gate fired on 40 of 48
  /// German rows, almost every one a record with no portion rows at all —
  /// there the dropdown offers `g`, `oz`, `g/ml` and nothing that means *a
  /// slice*, so the warning would point at a control that cannot answer it,
  /// the #973 anti-pattern; gated, 3 of 48. Where such a record does declare
  /// a serving, [servingIsAssumed] marks the row without holding it back
  /// (#1596). An unavailable lookup counts as
  /// no portions too: a transient outage says nothing about the food and
  /// must not raise a flag the next search would clear. **A count was
  /// stated**: `_initialUnit` consults the word only under one, so without
  /// it there was no match to miss. **Nothing matched**: a tie is a hit, and
  /// the query words are tried after the key exactly as `_initialUnit` tries
  /// them, so this asks what that method asked and nothing more. **Not a
  /// photo read**: most survey records the app can see carry no size row,
  /// so a photo warning would fire on most photo rows and become wallpaper;
  /// the batch banner is the marker there.
  ///
  /// Cleared by `unitChosenByUser` like the rest of [amountNeedsCheck]:
  /// picking a unit is the answer the warning asks for, and the dropdown
  /// holds every portion the food has.
  bool get portionKeyMissed {
    final key = resolved.parsed.portion;
    final food = meal;
    if (key == null || food == null || fromPhoto) return false;
    if (resolved.parsed.quantity == null) return false;
    if (food.portionsUnavailable || food.portions.isEmpty) return false;
    return matchPortionToKey(key, food.portions) == null &&
        matchPortionToQuery(resolved.parsed.query, food.portions) == null;
  }

  /// True when a count was multiplied by a product's serving, and nothing in
  /// the food's data says that one serving is one of what was counted.
  ///
  /// "Zwei Scheiben Käse" on a product that declares "100 g" became 200 g,
  /// on a row that looked settled (#1596). The number is the label's, but
  /// reading it as one slice was the app's guess. [servingNamesOne] tells
  /// the two apart by the serving's own text.
  ///
  /// **Marked, never held back.** Unlike [amountNeedsCheck] this row still
  /// joins the batch: the guess is often right — a "20 g" ham serving is
  /// one slice — and a meal that cannot be logged until every row is
  /// answered is a meal that is not logged at all.
  ///
  /// Quiet where the count has an answer: a food with [MealEntity.portions]
  /// (where the model named one, a miss is [portionKeyMissed]), a serving
  /// the user asked for by that name, the user's own foods and recipes,
  /// whose serving they set themselves, and an accepted estimate, whose
  /// serving is one of what was counted. Quiet too when the portions could
  /// not be looked up, for the reason [portionKeyMissed] gives, and about
  /// the size word on a photo row (#1159) — though not about a photo's count.
  ///
  /// Settled by a unit or an amount from the user, for the food they saw
  /// ([servingSettled]).
  bool get servingIsAssumed {
    final food = meal;
    if (food == null || servingSettled) return false;
    // False as well for a food whose serving cannot be scaled: it is not
    // among [allowedUnits].
    if (!isPortionUnit(effectiveUnit)) return false;
    if (food.portions.isNotEmpty || food.portionsUnavailable) return false;
    if (food.source == MealSourceEntity.custom ||
        food.source == MealSourceEntity.recipe ||
        food.isAiEstimate) {
      return false;
    }
    final parsed = resolved.parsed;
    final key = fromPhoto ? null : parsed.portion;
    final stated = parsed.unit;
    if (key == null && stated != null && isPortionUnit(stated)) return false;
    // A label is in the language of the shop, so either name may be on it.
    return ![
      parsed.query,
      ?parsed.userQuery,
    ].any((name) => servingNamesOne(food.servingSize, key: key, query: name));
  }

  /// True when the amount on this row is the app's flat fallback — neither
  /// stated by the user nor carried by the food record.
  ///
  /// The gap [amountNeedsCheck] cannot see, and deliberately so: that getter
  /// requires `resolved.parsed.quantity != null`, so it only ever speaks about
  /// a number somebody supplied. When nobody supplies one the row falls to
  /// 100 g (1 oz imperial) and says nothing at all — the case where the app
  /// guesses hardest is the one case it stayed quiet about. #864.
  ///
  /// **Weaker than [amountNeedsCheck], and rendered more quietly.** That flag
  /// means "this number probably does not mean what you think"; this one only
  /// means "this number is not yours". 100 g is a defensible neutral — the
  /// nutriments are published per 100 g, so it is the one figure here nobody
  /// invented — and a warning that fires on every unquantified row would
  /// become wallpaper, which is exactly what the model-failure notices were
  /// shaped to avoid.
  ///
  /// Clears once the user types an amount: they have answered it.
  ///
  /// Gated on `servingQuantity`, and **not** on `scalableServingQuantity`.
  /// `_initialAmount` falls back to the flat number exactly when the numeric
  /// field is absent, so the wider getter would go quiet on rows the fallback
  /// really did fire on: OFF often leaves `servingQuantity` empty while
  /// `serving_size` carries "30 g" as text, and `scalableServingQuantity`
  /// reads the 30 out of it (#629). The row still shows 100.
  ///
  /// `hasServingValues` is not consulted either — it is true whenever
  /// `servingQuantity` is, so pairing them only looks like a stricter test.
  bool get amountIsProvisional =>
      !amountEditedByUser &&
      isResolved &&
      resolved.parsed.quantity == null &&
      meal?.servingQuantity == null;

  List<String> get allowedUnits => [
    // One entry per portion the food actually has — cup, slice, ounce —
    // rather than the single one `food_summary` picked. The values are
    // `serving`, `serving#1`, ...; `storedUnit` strips the suffix before
    // anything is written, so the published unit vocabulary is unchanged.
    // #864.
    if (meal?.portions.isNotEmpty ?? false)
      for (var i = 0; i < meal!.portions.length; i++) portionUnit(i)
    // Only when the serving can actually be scaled. `hasServingValues` is
    // also true for a record carrying nothing but `servingSize` text, and
    // `convertQuantityToBaseUnit` leaves those unscaled — so offering
    // `serving` there is a no-op dressed as a fix. Worse, it is the option
    // a user reaches for after reading `amountNeedsCheck`: picking it
    // relabels the row, clears the warning and logs the same wrong number.
    else if (meal?.servingQuantity != null)
      UnitDropdownItem.serving.toString(),
    // A food counted in servings has no weight, so nothing else (#1751).
    if (!(meal?.isCountedInServings ?? false)) ..._weightUnits,
  ];

  List<String> get _weightUnits => [
    if (meal?.isSolid ?? false) ...[
      UnitDropdownItem.g.toString(),
      UnitDropdownItem.oz.toString(),
    ],
    if (meal?.isLiquid ?? false) ...[
      UnitDropdownItem.ml.toString(),
      UnitDropdownItem.flOz.toString(),
    ],
    if (!(meal?.isSolid ?? false) && !(meal?.isLiquid ?? false)) ...[
      UnitDropdownItem.g.toString(),
      UnitDropdownItem.oz.toString(),
      UnitDropdownItem.ml.toString(),
      UnitDropdownItem.flOz.toString(),
    ],
    UnitDropdownItem.gml.toString(),
  ];

  String get effectiveUnit => unitFood == null && allowedUnits.contains(unit)
      ? unit
      : (meal?.isCountedInServings ?? false)
      ? UnitDropdownItem.serving.toString()
      : UnitDropdownItem.gml.toString();

  /// True when the row's number would reach the diary meaning something
  /// other than what was asked for.
  ///
  /// **Narrower than [amountNeedsCheck], deliberately.** That flag fires on
  /// every substituted unit, including substitutions that change nothing.
  /// A record measured in grams offers no `ml`, so `200ml Milch` becomes
  /// `200 g/ml` — same number, same base quantity, same energy, and a row
  /// that was right all along. The guard added for #973 (#975) held those
  /// back too, refusing an amount the user typed correctly and the app
  /// understood correctly.
  ///
  /// Three ways a number does go wrong, and each is checked on its own terms
  /// rather than inferred from the label:
  ///
  /// * **Nothing was stated** and the food cannot be counted, so the number
  ///   is a count about to be read as a weight — `2 Eier` as two grams. Or
  ///   a portion was named that the food's rows do not hold
  ///   ([portionKeyMissed]), so the count landed on the default row instead
  ///   of the one that was asked for. Or the number was never a count
  ///   ([ParsedMealItem.unitUnconfirmed]).
  /// * **A serving the food cannot scale.** `3 serving` against a record
  ///   with no scalable serving converts to a bare `3`, and so does
  ///   `3 g/ml` — numerically identical, both meaningless, so comparing the
  ///   two conversions cannot see it. Caught by asking what the unit *is*.
  /// * **The conversion moves the number**, `4oz` against a record that
  ///   cannot honour ounces being the plain case.
  ///
  /// A unit of another food ([unitFood]) always does: it is only kept there
  /// when this food has nothing equal.
  bool get amountWouldBeWrong {
    if (!amountNeedsCheck) return false;
    if (unitFood != null) return true;
    // Nothing to compare against: the count has no unit and no serving to
    // land on.
    if (resolved.parsed.unit == null) return true;
    // A serving the food cannot honour. Checked before the conversion, not
    // by it — see above.
    if (isPortionUnit(unit)) return true;
    final quantity = resolved.parsed.quantity;
    final food = meal;
    if (quantity == null || food == null) return true;
    return convertQuantityToBaseUnit(quantity, unit, food) !=
        convertQuantityToBaseUnit(quantity, effectiveUnit, food);
  }

  /// True when the row is left out because its count is past what the recipe
  /// makes ([countExceedsRecipe]). The one case of [amountWouldBeWrong] that
  /// a corrected amount settles; every other needs a unit.
  bool get countIsPastRecipe =>
      amountWouldBeWrong &&
      unitFood == null &&
      resolved.parsed.unit == null &&
      // No count at all, so no other amount settles it.
      !resolved.parsed.unitUnconfirmed &&
      countExceedsRecipe(meal, _servingsCount);

  /// Rows that will actually be written when the user confirms.
  ///
  /// [amountWouldBeWrong] excludes rather than merely annotates: an amount
  /// that would land meaning something else is not written to the diary on
  /// the user's behalf. Picking a unit clears it and the row rejoins the
  /// batch, so the way out is one tap on the control the warning already
  /// points at. #973.
  ///
  /// A food with [missingNutrients] is left out too, as everywhere else in
  /// the app.
  bool get willBeLogged =>
      isResolved && !skipped && !amountWouldBeWrong && missingNutrients.isEmpty;

  /// What is wrong with [amountText], or null when the row can be written.
  ///
  /// Deliberately **not** consulted by [willBeLogged]. A row the user
  /// mistyped is handed back to them to fix; dropping it from the batch
  /// instead would log the rest and say nothing about the one that was
  /// meant to be there.
  ///
  /// Asked on submit rather than on every keystroke — [amountText] is text
  /// precisely so that a half-typed "1," is not called wrong mid-edit.
  BulkAddQuantityError? get quantityError {
    final text = amountText.trim();
    final quantity = double.tryParse(text.replaceAll(',', '.'));
    // Shape first, because the other two need a number to compare against a
    // bound and "" and "1.234" do not supply one. The parse is checked
    // beside the pattern rather than after it, so that whatever the write
    // would actually parse is what the bounds below are read from.
    if (!bulkAddQuantityPattern.hasMatch(text) || quantity == null) {
      return BulkAddQuantityError.malformed;
    }
    if (quantity <= 0) return BulkAddQuantityError.tooSmall;
    if (quantity > bulkAddMaxQuantity) return BulkAddQuantityError.tooLarge;
    return null;
  }

  /// Same row, different food. [estimate] is taken as given: null drops it.
  BulkAddRow withFood(
    ResolvedMealItem resolved, {
    MealEstimate? estimate,
    BulkAddRow? beforeReplace,
  }) => BulkAddRow(
    resolved: resolved,
    selectedIndex: resolved.selectedIndex,
    amountText: amountText,
    unit: unit,
    skipped: skipped,
    unitChosenByUser: unitChosenByUser,
    amountEditedByUser: amountEditedByUser,
    fromPhoto: fromPhoto,
    estimate: estimate,
    beforeReplace: beforeReplace,
  );

  BulkAddRow copyWith({
    int? selectedIndex,
    String? amountText,
    String? unit,
    bool? skipped,
    bool? unitChosenByUser,
    bool? amountEditedByUser,
    bool? servingSettled,
    // A function, so that null can be set.
    MealEntity? Function()? unitFood,
    MealEstimate? estimate,
    bool? estimatePending,
  }) => BulkAddRow(
    resolved: resolved,
    selectedIndex: selectedIndex ?? this.selectedIndex,
    amountText: amountText ?? this.amountText,
    unit: unit ?? this.unit,
    skipped: skipped ?? this.skipped,
    unitChosenByUser: unitChosenByUser ?? this.unitChosenByUser,
    amountEditedByUser: amountEditedByUser ?? this.amountEditedByUser,
    fromPhoto: fromPhoto,
    servingSettled: servingSettled ?? this.servingSettled,
    unitFood: unitFood == null ? this.unitFood : unitFood(),
    estimate: estimate ?? this.estimate,
    estimatePending: estimatePending ?? this.estimatePending,
    beforeReplace: beforeReplace,
  );

  @override
  List<Object?> get props => [
    resolved.parsed.query,
    selectedIndex,
    amountText,
    unit,
    skipped,
    unitChosenByUser,
    amountEditedByUser,
    fromPhoto,
    servingSettled,
    unitFood,
    // The food, because replacing it can leave every field above as it was.
    meal,
    // A thin search hit and its full record are equal as meals.
    meal?.detailed,
    estimate,
    estimatePending,
    beforeReplace,
  ];
}

class BulkAddBloc extends Bloc<BulkAddEvent, BulkAddState> {
  final log = Logger('BulkAddBloc');

  final ResolveParsedMealsUseCase _resolveParsedMealsUseCase;
  final ReadMealTextUseCase _readMealTextUseCase;
  final ReadMealPhotoUseCase _readMealPhotoUseCase;

  /// Null leaves every miss as it is, with no estimate asked for.
  final EstimateMissedMealsUseCase? _estimateMissedMeals;

  /// Lets the model choose among each item's candidates after a line it
  /// read has been resolved. Null where nothing is wired, which reads every
  /// line as before.
  final PickResolvedMatchesUseCase? _matchPicker;

  /// Which read is current. Bumped by every parse, photo read and cancel, and
  /// compared after every await, so a result that lands for an earlier
  /// attempt is dropped. `emit.isDone` cannot do this: it only answers for a
  /// closed bloc, and a cancelled wait leaves the bloc very much open.
  int _attempt = 0;

  /// True when [attempt] is no longer the read the screen is waiting on.
  bool _superseded(int attempt) => attempt != _attempt;

  BulkAddBloc(
    this._resolveParsedMealsUseCase,
    this._readMealTextUseCase,
    this._readMealPhotoUseCase, {
    EstimateMissedMealsUseCase? estimateMissedMeals,
    PickResolvedMatchesUseCase? matchPicker,
  }) : _estimateMissedMeals = estimateMissedMeals,
       _matchPicker = matchPicker,
       super(const BulkAddInitial()) {
    on<ParseBulkTextEvent>(_onParse);
    on<ReadMealPhotoEvent>(_onReadPhoto);
    on<ReadMealPhotoFailedEvent>(
      (event, emit) => emit(BulkAddPhotoErrorState(event.error)),
    );
    on<CancelBulkReadEvent>(_onCancel);
    on<ChangeRowCandidateEvent>(_onChangeCandidate);
    on<ChangeRowAmountEvent>(_onChangeAmount);
    on<ChangeRowUnitEvent>(_onChangeUnit);
    on<ToggleRowSkippedEvent>(_onToggleSkipped);
    on<UseRowEstimateEvent>(_onUseEstimate);
    on<ReplaceRowFoodEvent>(_onReplaceFood);
    on<UndoReplaceRowFoodEvent>(
      (event, emit) =>
          _updateRow(event.rowIndex, emit, (row) => row.beforeReplace ?? row),
    );
    on<RemoveLoggedRowsEvent>(_onRemoveLogged);
  }

  Future<void> _onParse(
    ParseBulkTextEvent event,
    Emitter<BulkAddState> emit,
  ) async {
    // Emitted before the read, not after: with a key configured this waits
    // on a network round trip, and a screen that does nothing for two
    // seconds reads as broken.
    final attempt = ++_attempt;
    emit(BulkAddLoadingState(attempt: attempt));

    final reading = await _readMealTextUseCase.read(
      event.text,
      localeCode: event.localeCode,
    );
    if (emit.isDone || _superseded(attempt)) return;

    await _resolveAndEmit(
      reading.result,
      emit,
      attempt: attempt,
      usesImperialUnits: event.usesImperialUnits,
      source: reading.usedModel
          ? BulkAddReadSource.model
          : BulkAddReadSource.parser,
      modelFailure: reading.modelFailure,
      // Only a line a model read: the parser's rows were never shown to one,
      // and a failed model read is not worth a second request.
      pickMatchesFor: reading.usedModel ? event.text : null,
    );
  }

  /// A photo has no deterministic reader underneath it, so unlike the text
  /// path every failure here reaches the user. Saying "that did not work" is
  /// the honest outcome; quietly emitting no rows would leave the screen
  /// looking broken with nothing to act on.
  Future<void> _onReadPhoto(
    ReadMealPhotoEvent event,
    Emitter<BulkAddState> emit,
  ) async {
    final attempt = ++_attempt;
    emit(BulkAddLoadingState(attempt: attempt));

    final reading = await _readMealPhotoUseCase.read(
      event.photo,
      localeCode: event.localeCode,
      note: event.note,
    );
    if (emit.isDone || _superseded(attempt)) return;

    switch (reading) {
      case MealPhotoUnavailable():
        emit(const BulkAddPhotoErrorState(BulkAddPhotoError.unavailable));
      case MealPhotoFailed(:final failure):
        emit(
          BulkAddPhotoErrorState(switch (failure) {
            MealPhotoFailure.auth => BulkAddPhotoError.auth,
            // The provider will refuse this picture every time, so it lands
            // on "try another photo" rather than on "try again".
            MealPhotoFailure.rejectedImage => BulkAddPhotoError.unreadable,
            MealPhotoFailure.forbidden => BulkAddPhotoError.forbidden,
            MealPhotoFailure.unsupported => BulkAddPhotoError.unsupported,
            MealPhotoFailure.insecureDestination =>
              BulkAddPhotoError.insecureDestination,
            MealPhotoFailure.billing => BulkAddPhotoError.billing,
            MealPhotoFailure.cutOff => BulkAddPhotoError.cutOff,
            MealPhotoFailure.transient => BulkAddPhotoError.transient,
          }),
        );
      case MealPhotoRead(:final result):
        // An empty list is an answer, not a failure: the model looked and
        // found no food. It lands on the same "nothing to log" message the
        // text path uses rather than on an error, because nothing went
        // wrong — the photo just was not of a meal.
        await _resolveAndEmit(
          result,
          emit,
          attempt: attempt,
          usesImperialUnits: event.usesImperialUnits,
          source: BulkAddReadSource.photo,
        );
    }
  }

  /// Leaves the loading state and orphans the read in flight.
  ///
  /// Bumping [_attempt] is the whole mechanism: the handler still awaiting
  /// the read compares against it afterwards and returns without emitting.
  /// Back to [BulkAddInitial] rather than to the previous rows, because the
  /// text field still holds what was typed and a Search away from trying
  /// again is the state the user was in before they tapped it. Only while
  /// loading — a cancel that lands after the rows have does nothing, so a
  /// tap racing a late result cannot wipe rows the user is already reading.
  void _onCancel(CancelBulkReadEvent event, Emitter<BulkAddState> emit) {
    if (state is! BulkAddLoadingState) return;
    _attempt++;
    emit(const BulkAddInitial());
  }

  /// Shared by both readers: resolve whatever was extracted against the food
  /// database and emit the review rows. Which reader produced the items only
  /// changes [source] — everything downstream of here treats all three the
  /// same, which is what keeps the review screen honest about all of them.
  Future<void> _resolveAndEmit(
    MealTextParseResult parsed,
    Emitter<BulkAddState> emit, {
    required int attempt,
    required bool usesImperialUnits,
    required BulkAddReadSource source,
    MealTextModelFailure? modelFailure,
    String? pickMatchesFor,
  }) async {
    if (parsed.items.isEmpty) {
      // Nothing usable. The parser's own errors still go through so the
      // user is told why, rather than the screen just doing nothing.
      emit(
        BulkAddLoadedState(
          rows: const [],
          parseErrors: parsed.errors,
          usesImperialUnits: usesImperialUnits,
          source: source,
          modelFailure: modelFailure,
        ),
      );
      return;
    }

    final Map<int, ParsedMealItem> misses;
    try {
      var resolved = await _resolveParsedMealsUseCase.resolve(parsed.items);
      if (emit.isDone || _superseded(attempt)) return;
      misses = _missesToEstimate(resolved, source);

      final matchPicker = _matchPicker;
      if (matchPicker != null && pickMatchesFor != null) {
        resolved = await matchPicker.pick(pickMatchesFor, resolved);
        if (emit.isDone || _superseded(attempt)) return;
      }

      emit(
        BulkAddLoadedState(
          rows: [
            for (final (index, item) in resolved.indexed)
              BulkAddRow(
                resolved: item,
                selectedIndex: item.selectedIndex,
                amountText: _initialAmount(
                  item.parsed,
                  item.selected,
                  usesImperialUnits,
                ),
                unit: _initialUnit(
                  item.parsed,
                  item.selected,
                  usesImperialUnits,
                ),
                fromPhoto: source == BulkAddReadSource.photo,
                estimatePending: misses.containsKey(index),
              ),
          ],
          parseErrors: parsed.errors,
          usesImperialUnits: usesImperialUnits,
          source: source,
          modelFailure: modelFailure,
        ),
      );
    } catch (e, stackTrace) {
      log.severe('Bulk resolution failed', e, stackTrace);
      if (emit.isDone || _superseded(attempt)) return;
      emit(const BulkAddErrorState());
      return;
    }
    // After the rows are on screen, so nobody waits for an estimate to log
    // the foods that did match.
    if (misses.isNotEmpty) await _estimate(misses, emit, attempt);
  }

  /// The rows a model may be asked about, keyed by row index.
  ///
  /// Only where a model did the reading. Rows from the parser mean the
  /// feature is off or the model just failed, and neither is a reason to
  /// send something now.
  ///
  /// Not a row whose weight or volume the typed line does not confirm
  /// (#1759): without its unit the number would be estimated, and logged, as
  /// a count.
  Map<int, ParsedMealItem> _missesToEstimate(
    List<ResolvedMealItem> resolved,
    BulkAddReadSource source,
  ) {
    if (_estimateMissedMeals == null || source == BulkAddReadSource.parser) {
      return const {};
    }
    return Map.fromEntries(
      resolved.indexed
          .where((row) => row.$2.isMiss && !row.$2.parsed.unitUnconfirmed)
          .take(maxEstimatedFoods)
          .map((row) => MapEntry(row.$1, row.$2.parsed)),
    );
  }

  Future<void> _estimate(
    Map<int, ParsedMealItem> misses,
    Emitter<BulkAddState> emit,
    int attempt,
  ) async {
    final estimates = await _estimateMissedMeals!.estimate(
      misses.values.toList(),
    );
    if (emit.isDone || _superseded(attempt)) return;
    final current = state;
    if (current is! BulkAddLoadedState) return;

    final rows = [...current.rows];
    for (final (position, index) in misses.keys.indexed) {
      // Read as it is now: the user may have put a food here meanwhile, and
      // that settles the row.
      if (!rows[index].estimatePending) continue;
      rows[index] = rows[index].copyWith(
        estimate: estimates[position],
        estimatePending: false,
      );
    }
    emit(current.copyWith(rows: rows));
  }

  /// The parser leaves quantity null when the user stated none. Fall back to
  /// the same defaults the meal-detail screen already applies, so a bulk row
  /// and a hand-added row of the same food start from the same number.
  String _initialAmount(
    ParsedMealItem parsed,
    MealEntity? meal,
    bool usesImperialUnits,
  ) {
    final parsedQuantity = parsed.quantity;
    if (parsedQuantity != null) return _amountText(parsedQuantity);
    if (meal != null && meal.isCountedInServings) return '1';

    // The same gate as in [_initialUnit], so the number and its unit are both
    // the serving's or both the flat default's.
    final serving = meal?.servingQuantity;
    if (serving != null) return _amountText(serving);
    return usesImperialUnits ? '1' : '100';
  }

  /// The unit of the flat default, 100 g/ml or 1 oz.
  ///
  /// Always one the food offers ([BulkAddRow.allowedUnits]): an `oz` on a
  /// drink falls back to g/ml, and the ounce is logged as one millilitre.
  String _flatUnit(MealEntity? meal, bool usesImperialUnits) {
    if (!usesImperialUnits) return UnitDropdownItem.gml.toString();
    return (meal?.isLiquid ?? false)
        ? UnitDropdownItem.flOz.toString()
        : UnitDropdownItem.oz.toString();
  }

  String _initialUnit(
    ParsedMealItem parsed,
    MealEntity? meal,
    bool usesImperialUnits,
  ) {
    final parsedUnit = parsed.unit;
    if (parsedUnit != null) return parsedUnit;

    final fallback = _flatUnit(meal, usesImperialUnits);
    if (meal == null) return fallback;
    // A weight that lost its unit counts neither portions nor servings.
    if (parsed.unitUnconfirmed) return fallback;

    // The user named a portion, so their word decides which — "3 slices of
    // bread" is slices, not the cup that happens to sort first. Above the
    // bare-count rule below, because that rule cannot tell the two apart and
    // would take the default.
    //
    // Only ever *narrows* the choice: no match leaves the preselection
    // exactly as it was, which is decision 7 — nothing changes for anyone
    // who did not name a portion.
    if (parsed.quantity != null) {
      // The model's own word first, then the user's. A photograph has no
      // typed text to search, so `portion` is the only thing that can name a
      // slice there; where both exist they usually agree, and the model saw
      // the food. The key is English in every locale and goes against the
      // English label; the user's words go against the localized one.
      final named =
          matchPortionToKey(parsed.portion, meal.portions) ??
          matchPortionToQuery(parsed.query, meal.portions);
      if (named != null) return portionUnit(named);
    }

    // A bare count means "N of them", and when the record's serving can be
    // scaled that is precisely what a serving is — so `2 eggs` is two
    // servings. Falling through to grams instead turned a count into a
    // weight and logged two grams of egg (#622).
    //
    // Gate on `servingQuantity`, not `hasServingValues`: the latter is also
    // true for a record with only unparseable `servingSize` text, which
    // `convertQuantityToBaseUnit` leaves unscaled. Labelling those `serving`
    // would rename the bug rather than fix it — the row would read
    // "2 serving" and still log 2 g. Those fall through to the weight
    // default below and are marked by `BulkAddRow.amountNeedsCheck`.
    if (parsed.quantity != null && meal.servingQuantity != null) {
      return UnitDropdownItem.serving.toString();
    }

    // Not `hasServingValues` here either: serving text without a number,
    // `''` included, gives [_initialAmount] nothing, so the row holds the flat
    // "1" that means an ounce.
    if (meal.servingQuantity != null) {
      return meal.servingUnit ?? UnitDropdownItem.gml.toString();
    }
    // The flat 100 may still be named in the g or ml of the serving text. Any
    // other unit there would make it something else, such as 100 oz.
    final own = meal.hasServingValues ? meal.servingUnit : null;
    if (!usesImperialUnits &&
        (own == UnitDropdownItem.g.toString() ||
            own == UnitDropdownItem.ml.toString())) {
      return own!;
    }
    return fallback;
  }

  /// Formats a quantity for the amount field, which accepts at most two
  /// decimals, as does the submit check. A converted imperial quantity has
  /// many more: `1 lb` is 453.59237 g. Prefilling that verbatim produced a row
  /// the submit check refused, with a message naming only the field, and
  /// because that check aborts the batch, one such row blocked every correct
  /// row beside it. Rounding here is what keeps the prefill and the check in
  /// step.
  ///
  /// The floor is the same concern from the other end: a positive quantity
  /// below 0.005 would round to zero, which the check rejects for being
  /// non-positive.
  static String _amountText(double value) {
    final rounded = double.parse(value.toStringAsFixed(2));
    final quantity = rounded <= 0 && value > 0 ? 0.01 : rounded;
    return quantity == quantity.roundToDouble()
        ? quantity.toInt().toString()
        : quantity.toString();
  }

  void _onChangeCandidate(
    ChangeRowCandidateEvent event,
    Emitter<BulkAddState> emit,
  ) {
    final current = state;
    final imperial = current is BulkAddLoadedState && current.usesImperialUnits;

    _updateRow(event.rowIndex, emit, (row) {
      if (event.candidateIndex == row.selectedIndex) return row;
      final moved = row.copyWith(
        selectedIndex: event.candidateIndex,
        servingSettled: false,
      );
      // A different food means different defaults. Re-derive them, or the
      // row keeps the previous candidate's unit — picking a countable
      // record after an uncountable one cleared the "check the unit"
      // warning while the amount stayed a weight, which is the #622
      // failure again with the warning switched off. Only for a pristine
      // row: anything the user typed or chose outranks a default, as long as
      // the new food has the unit.
      final sameUnit = moved.isPristine ? null : _unitOnNewFood(row, moved);
      if (sameUnit != null) {
        return moved.copyWith(unit: sameUnit, unitFood: () => null);
      }
      // An amount typed next to our `oz` stays an ounce on a drink, and the
      // other way round. Left alone, 8 oz would be logged as 8 g/ml. An ounce
      // that only the text stated is held back below instead.
      final lostOunce =
          !moved.isPristine &&
          !(moved.meal?.isCountedInServings ?? false) &&
          moved.effectiveUnit != moved.unit &&
          (moved.unit == UnitDropdownItem.oz.toString() ||
              moved.unit == UnitDropdownItem.flOz.toString());
      if (lostOunce &&
          (moved.unitChosenByUser || row.resolved.parsed.unit == null)) {
        return moved.copyWith(
          unit: _flatUnit(moved.meal, true),
          unitFood: () => null,
        );
      }
      // An amount typed for a unit the new food lacks is neither dropped nor
      // read in another unit; the row asks. Except on a food that only has
      // servings (#1751), where there is no unit to ask for.
      if (moved.amountEditedByUser &&
          !(moved.meal?.isCountedInServings ?? false)) {
        return moved.copyWith(unitFood: () => row.unitFood ?? row.meal);
      }
      return moved.copyWith(
        amountText: _initialAmount(row.resolved.parsed, moved.meal, imperial),
        unit: _initialUnit(row.resolved.parsed, moved.meal, imperial),
        unitChosenByUser: false,
        amountEditedByUser: false,
        unitFood: () => null,
      );
    });
  }

  /// The unit of [row] as the food of [moved] offers it, or null when that
  /// food does not have it.
  ///
  /// A portion is found by its label: `serving#1` only says where it stands
  /// in the list of the food it was picked on.
  static String? _unitOnNewFood(BulkAddRow row, BulkAddRow moved) {
    final unit = row.unit;
    final food = moved.meal;
    if (food == null) return null;

    if (!isPortionUnit(unit)) {
      if (moved.allowedUnits.contains(unit)) return unit;
      // A food without g or ml takes the same number as g/ml.
      final sameNumber =
          unit == UnitDropdownItem.g.toString() ||
          unit == UnitDropdownItem.ml.toString();
      return sameNumber && !food.isCountedInServings ? unit : null;
    }

    final before = (row.unitFood ?? row.meal)?.portions ?? const [];
    // The one serving on a label, on both foods. What it holds on the new
    // one is for `servingIsAssumed` to question.
    if (before.isEmpty && food.portions.isEmpty) {
      return moved.allowedUnits.contains(unit) ? unit : null;
    }
    final index = effectivePortionIndex(unit);
    if (index >= before.length) return null;
    final same = food.portions.indexWhere(
      (portion) => isSamePortion(portion, before[index]),
    );
    return same < 0 ? null : portionUnit(same);
  }

  void _onChangeAmount(ChangeRowAmountEvent event, Emitter<BulkAddState> emit) {
    _updateRow(
      event.rowIndex,
      emit,
      (row) => row.copyWith(
        amountText: event.amountText,
        amountEditedByUser: true,
        servingSettled: true,
      ),
    );
  }

  void _onChangeUnit(ChangeRowUnitEvent event, Emitter<BulkAddState> emit) {
    _updateRow(
      event.rowIndex,
      emit,
      // Picking a unit answers the question `amountNeedsCheck` was asking,
      // so the row stops asking it.
      (row) => row.copyWith(
        unit: event.unit,
        unitChosenByUser: true,
        servingSettled: true,
        unitFood: () => null,
      ),
    );
  }

  void _onUseEstimate(UseRowEstimateEvent event, Emitter<BulkAddState> emit) {
    _updateRow(event.rowIndex, emit, (row) {
      // Only a miss, or a row already on an estimate: a database food is
      // never overwritten by one.
      if (row.isResolved && !row.usesEstimate) return row;
      final parsed = row.resolved.parsed;
      final estimated = row.withFood(
        ResolvedMealItem(
          parsed: parsed,
          candidates: [estimatedMeal(parsed, event.estimate)],
          selectedIndex: 0,
          confidence: 1,
        ),
        estimate: event.estimate,
      );
      // An edit after accepting keeps the amount the row has by now.
      if (row.usesEstimate) return estimated;
      return estimated.copyWith(
        amountText: _amountText(parsed.quantity ?? 1),
        unit: statedBaseAmount(parsed) == null
            ? UnitDropdownItem.serving.toString()
            : parsed.unit,
      );
    });
  }

  Future<void> _onReplaceFood(
    ReplaceRowFoodEvent event,
    Emitter<BulkAddState> emit,
  ) async {
    final attempt = _attempt;
    final current = state;
    final imperial = current is BulkAddLoadedState && current.usesImperialUnits;
    BulkAddRow? before;
    BulkAddRow? replaced;
    _updateRow(event.rowIndex, emit, (row) {
      before = row;
      return replaced = _rowWithFood(row, event.meal, imperial);
    });
    if (replaced == null) return;

    // A search hit from Open Food Facts carries no serving, so "2 X" would be
    // held back on a product that has one. The row shows the hit at once and
    // takes the full record when it arrives, as meal detail does.
    final full = await _resolveParsedMealsUseCase.fullOffRecord(event.meal);
    if (full == null || emit.isDone || _superseded(attempt)) return;
    _updateRow(event.rowIndex, emit, (row) {
      if (!identical(row.meal, event.meal)) return row;
      // Untouched since, it starts again from what the user had before, so
      // "3 servings" survives when the full record has servings after all.
      final from = row == replaced ? before! : row;
      return _rowWithFood(from, full, imperial);
    });
  }

  BulkAddRow _rowWithFood(BulkAddRow row, MealEntity meal, bool imperial) {
    final parsed = row.resolved.parsed;
    final replaced = row.withFood(
      ResolvedMealItem(
        parsed: parsed,
        candidates: [meal],
        selectedIndex: 0,
        confidence: 1,
      ),
      // Settled, or an undo would wait for an answer that has come and gone.
      beforeReplace: row.beforeReplace ?? row.copyWith(estimatePending: false),
    );
    // What the user typed stays, unless it was in a unit the new food does
    // not have: "2 servings" must not turn into 2 g.
    if (!row.isPristine && replaced.effectiveUnit == row.unit) {
      return replaced;
    }
    return replaced.copyWith(
      amountText: _initialAmount(parsed, meal, imperial),
      unit: _initialUnit(parsed, meal, imperial),
      unitChosenByUser: false,
      amountEditedByUser: false,
    );
  }

  void _onToggleSkipped(
    ToggleRowSkippedEvent event,
    Emitter<BulkAddState> emit,
  ) {
    _updateRow(
      event.rowIndex,
      emit,
      (row) => row.copyWith(skipped: !row.skipped),
    );
  }

  void _onRemoveLogged(
    RemoveLoggedRowsEvent event,
    Emitter<BulkAddState> emit,
  ) {
    final current = state;
    if (current is! BulkAddLoadedState) return;
    emit(
      current.copyWith(
        rows: [
          for (final row in current.rows)
            if (!event.logged.any(
              (gone) => identical(gone.resolved, row.resolved),
            ))
              row,
        ],
      ),
    );
  }

  void _updateRow(
    int index,
    Emitter<BulkAddState> emit,
    BulkAddRow Function(BulkAddRow) change,
  ) {
    final current = state;
    if (current is! BulkAddLoadedState) return;
    if (index < 0 || index >= current.rows.length) return;

    final rows = [...current.rows];
    rows[index] = change(rows[index]);
    emit(current.copyWith(rows: rows));
  }
}
