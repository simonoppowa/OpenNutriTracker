import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_all_recipes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/soft_text_score.dart';
import 'package:opennutritracker/features/recipes/util/recipe_ingredient_line.dart';

part 'recipe_import_review_event.dart';
part 'recipe_import_review_state.dart';

/// Matches one recipe from another app's file to foods, for the user to
/// check. Nothing is written before [SaveImportedRecipeEvent] (#503).
class RecipeImportReviewBloc
    extends Bloc<RecipeImportReviewEvent, RecipeImportReviewState> {
  /// Ingredients searched at the same time. Each one queries two food
  /// databases, and a recipe can hold a hundred.
  static const _searchesAtOnce = 4;

  final _log = Logger('RecipeImportReviewBloc');

  final ResolveParsedMealsUseCase _resolve;
  final ComputeRecipeNutritionUseCase _compute;
  final GetAllRecipesUseCase _getAllRecipes;
  final SaveRecipeUseCase _saveRecipe;

  RecipeImportReviewBloc(
    this._resolve,
    this._compute,
    this._getAllRecipes,
    this._saveRecipe,
    SchemaOrgRecipe recipe,
  ) : super(
        RecipeImportReviewState(
          recipe: recipe,
          rows: [
            for (final text in recipe.ingredients)
              RecipeImportRow(line: RecipeIngredientLine.parse(text)),
          ],
          servings: recipe.servings,
          servingWeight: recipe.nutrition?.servingWeight,
        ),
      ) {
    on<SearchImportIngredientsEvent>(_onSearch);
    on<ChooseImportFoodEvent>(
      (event, emit) => _editRow(
        event.index,
        emit,
        (row) => _withFood(row, event.meal, isSure: true),
      ),
    );
    on<SetImportAmountEvent>(
      (event, emit) => _editRow(
        event.index,
        emit,
        (row) => _withAmount(row, event.amount, event.unit),
      ),
    );
    on<ConfirmImportRowEvent>(
      (event, emit) =>
          _editRow(event.index, emit, (row) => row.copyWith(confirmed: true)),
    );
    on<ToggleImportRowLeftOutEvent>(
      (event, emit) => _editRow(
        event.index,
        emit,
        (row) => row.copyWith(leftOut: !row.leftOut),
      ),
    );
    on<SetImportServingsEvent>((event, emit) {
      final servings = event.servings;
      emit(_next(edited: true, servings: () => servings));
    });
    on<SetImportServingWeightEvent>((event, emit) {
      final weight = event.weight;
      emit(
        _next(
          edited: true,
          servingWeight: () =>
              weight != null && weight > 0 && weight <= 10000 ? weight : null,
        ),
      );
    });
    on<SetImportNutritionSourceEvent>(
      (event, emit) => emit(_next(useFileNutrition: event.useFileNutrition)),
    );
    on<SaveImportedRecipeEvent>(_onSave);
  }

  /// Rows are looked up again after every await: the user can already work on
  /// the first ones while the rest are being searched.
  Future<void> _onSearch(
    SearchImportIngredientsEvent event,
    Emitter<RecipeImportReviewState> emit,
  ) async {
    for (var start = 0; start < state.rows.length; start += _searchesAtOnce) {
      final batch = [
        for (
          var i = start;
          i < start + _searchesAtOnce && i < state.rows.length;
          i++
        )
          if (!state.rows[i].searched && state.rows[i].line.query != null) i,
      ];
      var resolved = const <ResolvedMealItem>[];
      try {
        resolved = await _resolve.resolve([
          for (final i in batch) state.rows[i].line.searchItem!,
        ]);
      } catch (e, stackTrace) {
        _log.warning('Searching recipe ingredients failed', e, stackTrace);
      }
      if (emit.isDone) return;

      final rows = [...state.rows];
      for (var i = start; i < start + _searchesAtOnce && i < rows.length; i++) {
        final at = batch.indexOf(i);
        final result = at >= 0 && at < resolved.length ? resolved[at] : null;
        var row = rows[i].copyWith(
          searched: true,
          candidates: result?.candidates,
        );
        final found = result?.selected;
        if (found != null && row.meal == null) {
          row = _withFood(
            row,
            found,
            isSure:
                !result!.isLowConfidence && _namesAllOf(found, row.line.query!),
          );
        }
        rows[i] = row;
      }
      emit(_next(rows: rows));
    }
  }

  /// True when every word of [query] is in the food's name. "Milk" is a fair
  /// score for "coconut milk", and still another food.
  static bool _namesAllOf(MealEntity meal, String query) {
    final name = tokenize('${meal.name} ${meal.brands ?? ''}');
    return tokenize(
      query,
    ).every((word) => name.any((other) => tokenSimilarity(word, other) >= 0.7));
  }

  RecipeImportRow _withFood(
    RecipeImportRow row,
    MealEntity meal, {
    required bool isSure,
  }) {
    // An amount the user typed is a weight that holds for any food, unless it
    // counts servings of the previous one or this one has no weight.
    final counted = meal.isCountedInServings;
    final ownGrams = row.amountIsOwn && row.unit != 'serving' && !counted
        ? row.grams
        : null;
    final proposed = proposeAmount(row.line, meal);
    final value = ownGrams ?? proposed?.value;
    final amount = value == null
        ? null
        : double.parse(value.toStringAsFixed(1));
    final unit = counted
        ? 'serving'
        : meal.isLiquid
        ? 'ml'
        : 'g';
    return RecipeImportRow(
      line: row.line,
      searched: row.searched,
      candidates: row.candidates,
      meal: meal,
      amount: amount,
      unit: unit,
      grams: _toGrams(amount, unit, meal),
      foodIsSure: isSure,
      amountIsSure: ownGrams != null || (proposed?.isCertain ?? false),
      amountIsOwn: ownGrams != null,
      leftOut: row.leftOut,
    );
  }

  RecipeImportRow _withAmount(
    RecipeImportRow row,
    double amount,
    String unit,
  ) => RecipeImportRow(
    line: row.line,
    searched: row.searched,
    candidates: row.candidates,
    meal: row.meal,
    amount: amount,
    unit: unit,
    grams: _toGrams(amount, unit, row.meal),
    foodIsSure: row.foodIsSure || row.confirmed,
    amountIsSure: true,
    amountIsOwn: true,
    leftOut: row.leftOut,
  );

  double? _toGrams(double? amount, String? unit, MealEntity? meal) =>
      amount == null || unit == null || !amount.isFinite || amount <= 0
      ? null
      : _compute.convertAmountToGrams(
          amount: amount,
          unit: unit,
          servingQuantityG: meal?.servingQuantity,
        );

  void _editRow(
    int index,
    Emitter<RecipeImportReviewState> emit,
    RecipeImportRow Function(RecipeImportRow) change,
  ) {
    if (index < 0 || index >= state.rows.length) return;
    final rows = [...state.rows];
    rows[index] = change(rows[index]);
    emit(_next(rows: rows, edited: true));
  }

  RecipeImportReviewState _next({
    List<RecipeImportRow>? rows,
    int? Function()? servings,
    double? Function()? servingWeight,
    bool? useFileNutrition,
    bool? edited,
    RecipeImportSaveStatus? saveStatus,
  }) => RecipeImportReviewState(
    recipe: state.recipe,
    rows: rows ?? state.rows,
    servings: servings == null ? state.servings : servings(),
    servingWeight: servingWeight == null
        ? state.servingWeight
        : servingWeight(),
    useFileNutrition: useFileNutrition ?? state.useFileNutrition,
    edited: edited ?? state.edited,
    // A search result landing during a save must not end the save.
    saveStatus:
        saveStatus ??
        (state.saveStatus == RecipeImportSaveStatus.saving
            ? RecipeImportSaveStatus.saving
            : RecipeImportSaveStatus.idle),
  );

  Future<void> _onSave(
    SaveImportedRecipeEvent event,
    Emitter<RecipeImportReviewState> emit,
  ) async {
    if (!state.canSave) return;
    final source = state.recipe;
    emit(_next(saveStatus: RecipeImportSaveStatus.saving));
    try {
      final existing = _getAllRecipes.getAll();
      if (!event.asCopy && existing.any(source.isSameAs)) {
        emit(_next(saveStatus: RecipeImportSaveStatus.askDuplicate));
        return;
      }

      final now = DateTime.now();
      final idIsTaken = existing.any((r) => r.id == source.contentId);
      await _saveRecipe.save(
        RecipeEntity(
          id: idIsTaken ? IdGenerator.getUniqueID() : source.contentId,
          name: source.name,
          description: _description(event.labels),
          ingredients: state.useFileNutrition
              ? [_fileNutritionIngredient(event.labels)]
              : [
                  for (final row in state.rows)
                    if (row.isCounted)
                      RecipeIngredientEntity(
                        snapshotMeal: row.meal!,
                        amount: row.amount!,
                        unit: row.unit!,
                        convertedAmountG: row.grams!,
                      ),
                ],
          // Worked out from the ingredients by SaveRecipeUseCase.
          totalWeightG: 0,
          aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
          createdAt: now,
          updatedAt: now,
          servingsCount: state.servings,
        ),
      );
      emit(_next(saveStatus: RecipeImportSaveStatus.saved));
    } catch (e, stackTrace) {
      _log.severe('Saving an imported recipe failed', e, stackTrace);
      emit(_next(saveStatus: RecipeImportSaveStatus.failed));
    }
  }

  /// The file's description plus what the recipe's figures do not cover, so
  /// that an ingredient without a weight is still named after the import.
  String? _description(RecipeImportLabels labels) {
    final listed = [
      for (final row in state.rows)
        if (state.useFileNutrition || row.leftOut)
          row.line.text.isEmpty ? labels.unreadable : row.line.text,
    ];
    final parts = [
      ?state.recipe.description,
      if (listed.isNotEmpty)
        [
          state.useFileNutrition ? labels.ingredientsInFile : labels.notCounted,
          for (final line in listed) '- $line',
        ].join('\n'),
    ];
    return parts.isEmpty ? null : parts.join('\n\n');
  }

  /// The file's figures as the recipe's only ingredient: one "food" whose
  /// serving is a serving of the recipe.
  RecipeIngredientEntity _fileNutritionIngredient(RecipeImportLabels labels) {
    final nutrition = state.recipe.nutrition!;
    final weight = state.servingWeight!;
    final servings = state.servings!;
    double? per100(double? perServing) =>
        perServing == null ? null : perServing * 100 / weight;
    return RecipeIngredientEntity(
      snapshotMeal: MealEntity(
        code: IdGenerator.getUniqueID(),
        name: labels.fileNutritionFood,
        url: null,
        mealQuantity: null,
        mealUnit: 'g',
        servingQuantity: weight,
        servingUnit: 'g',
        servingSize: null,
        nutriments: MealNutrimentsEntity(
          energyKcal100: per100(nutrition.kcal),
          carbohydrates100: per100(nutrition.carbs),
          fat100: per100(nutrition.fat),
          proteins100: per100(nutrition.protein),
          sugars100: per100(nutrition.sugars),
          saturatedFat100: per100(nutrition.saturatedFat),
          fiber100: per100(nutrition.fiber),
        ),
        source: MealSourceEntity.custom,
      ),
      amount: servings.toDouble(),
      unit: 'serving',
      convertedAmountG: servings * weight,
    );
  }
}
