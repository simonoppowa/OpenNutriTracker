part of 'recipe_import_review_bloc.dart';

/// What the user is asked to look at on a row before it counts as settled.
enum RecipeImportCheck { food, amount, energy }

class RecipeImportRow extends Equatable {
  final RecipeIngredientLine line;

  /// False until the food search for this row came back.
  final bool searched;
  final List<MealEntity> candidates;
  final MealEntity? meal;

  /// [amount] in [unit], and the same as grams (or ml). [grams] is null when
  /// nothing says what the amount weighs.
  final double? amount;
  final String? unit;
  final double? grams;

  final bool foodIsSure;
  final bool amountIsSure;

  /// The user confirmed the row as it stands.
  final bool confirmed;

  /// The user typed the amount, so another food does not replace it.
  final bool amountIsOwn;
  final bool leftOut;

  const RecipeImportRow({
    required this.line,
    this.searched = false,
    this.candidates = const [],
    this.meal,
    this.amount,
    this.unit,
    this.grams,
    this.foodIsSure = false,
    this.amountIsSure = false,
    this.confirmed = false,
    this.amountIsOwn = false,
    this.leftOut = false,
  });

  bool get isSearching => !searched && meal == null && !leftOut;
  bool get hasNoFood => searched && meal == null;

  /// A food without a usable amount. It would add nothing to the recipe.
  bool get needsAmount => meal != null && (grams == null || grams! <= 0);

  Set<RecipeImportCheck> get checks => confirmed || meal == null
      ? const {}
      : {
          if (!foodIsSure) RecipeImportCheck.food,
          if (!amountIsSure && !needsAmount) RecipeImportCheck.amount,
          if (meal!.nutriments.energyKcal100 == null) RecipeImportCheck.energy,
        };

  /// Goes into the recipe with a known food and weight.
  bool get isCounted =>
      !leftOut && meal != null && !needsAmount && checks.isEmpty;

  bool get isSettled => leftOut || isCounted;

  double? get kcal {
    final per100 = meal?.nutriments.energyKcal100;
    return per100 == null || grams == null ? null : per100 * grams! / 100;
  }

  RecipeImportRow copyWith({
    bool? searched,
    List<MealEntity>? candidates,
    bool? confirmed,
    bool? leftOut,
  }) => RecipeImportRow(
    line: line,
    searched: searched ?? this.searched,
    candidates: candidates ?? this.candidates,
    meal: meal,
    amount: amount,
    unit: unit,
    grams: grams,
    foodIsSure: foodIsSure,
    amountIsSure: amountIsSure,
    confirmed: confirmed ?? this.confirmed,
    amountIsOwn: amountIsOwn,
    leftOut: leftOut ?? this.leftOut,
  );

  @override
  List<Object?> get props => [
    line,
    searched,
    candidates,
    meal,
    // MealEntity compares by code and name only.
    meal?.source,
    amount,
    unit,
    grams,
    foodIsSure,
    amountIsSure,
    confirmed,
    amountIsOwn,
    leftOut,
  ];
}

enum RecipeImportSaveStatus { idle, saving, askDuplicate, saved, failed }

class RecipeImportReviewState extends Equatable {
  final SchemaOrgRecipe recipe;
  final List<RecipeImportRow> rows;
  final int? servings;
  final bool useFileNutrition;

  /// Weight of one serving for the file's figures, which are per serving
  /// while the app stores nutrition per 100 g.
  final double? servingWeight;

  /// The user changed something that leaving the screen would lose.
  final bool edited;
  final RecipeImportSaveStatus saveStatus;

  const RecipeImportReviewState({
    required this.recipe,
    required this.rows,
    required this.servings,
    required this.servingWeight,
    this.useFileNutrition = false,
    this.edited = false,
    this.saveStatus = RecipeImportSaveStatus.idle,
  });

  /// None is fine for matched foods. A number the recipe cannot have is not
  /// dropped on the quiet, it stops the save.
  bool get servingsAreValid =>
      servings == null || servings! >= 1 && servings! <= maxServings;
  static const maxServings = 1000;

  int get openRows => rows.where((r) => !r.isSettled).length;

  bool get canSave {
    if (saveStatus == RecipeImportSaveStatus.saving ||
        saveStatus == RecipeImportSaveStatus.saved ||
        !servingsAreValid) {
      return false;
    }
    return useFileNutrition
        ? recipe.nutrition != null && servings != null && servingWeight != null
        : openRows == 0 && rows.any((r) => r.isCounted);
  }

  @override
  List<Object?> get props => [
    recipe,
    rows,
    servings,
    servingWeight,
    useFileNutrition,
    edited,
    saveStatus,
  ];
}
