import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/presentation/user_image_edit.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

part 'recipe_builder_event.dart';
part 'recipe_builder_state.dart';

class RecipeBuilderBloc
    extends Bloc<RecipeBuilderEvent, RecipeBuilderState> {
  final ComputeRecipeNutritionUseCase _computeUseCase;
  final SaveRecipeUseCase _saveUseCase;

  /// The state an existing recipe, a copy of one, or a new one with
  /// ingredients filled in (#843) opened with, after the first recompute.
  /// None of them is ever empty, so Back compares against this to tell
  /// whether anything was edited (#1443). Null for a new, empty recipe.
  RecipeBuilderState? get loadedState => _loadedState;
  RecipeBuilderState? _loadedState;

  /// The picture of the open recipe; [RecipeBuilderState.imagePath] shows it.
  /// Null for a duplicate, which has no id to file one under until it is
  /// saved.
  UserImageEdit? get image => _image;
  UserImageEdit? _image;

  RecipeBuilderBloc(this._computeUseCase, this._saveUseCase)
      : super(RecipeBuilderState.initial()) {
    on<InitializeBuilderEvent>(_onInitialize);
    on<UpdateNameEvent>(_onUpdateName);
    on<UpdateDescriptionEvent>(_onUpdateDescription);
    on<UpdateServingsCountEvent>(_onUpdateServings);
    on<UpdateTagsEvent>((event, emit) {
      emit(state.copyWith(tags: event.tags));
    });
    on<UpdateImagePathEvent>((event, emit) {
      emit(state.copyWith(
        imagePath: event.imagePath,
        clearImagePath: event.imagePath == null,
      ));
    });
    on<AddIngredientEvent>(_onAddIngredient);
    on<UpdateIngredientEvent>(_onUpdateIngredient);
    on<RemoveIngredientEvent>(_onRemoveIngredient);
    on<UpdateTotalWeightEvent>(_onUpdateTotalWeight);
    on<ResetTotalWeightEvent>(_onResetTotalWeight);
    on<SaveRecipeEvent>(_onSave);
  }


  void _onInitialize(
    InitializeBuilderEvent event,
    Emitter<RecipeBuilderState> emit,
  ) {
    if (event.existing == null) {
      // Generate the recipe id eagerly so that a photo can be attached before
      // the first save, which files it under recipe_images/<id>.webp.
      emit(RecipeBuilderState.initial().copyWith(
        id: IdGenerator.getUniqueID(),
        ingredients: event.ingredients,
      ));
      if (event.ingredients.isNotEmpty) {
        _recompute(emit);
        _loadedState = state;
      }
    } else {
      final r = event.existing!;
      // Empty id is the sentinel used by the duplicate-recipe action: keep
      // the field values but treat the builder as a fresh create. The copy
      // gets its own id right away, like a new recipe above.
      final isDuplicate = r.id.isEmpty;
      // The override flag is not persisted, but an unedited total is always
      // the exact sum of the stored ingredient grams, so any difference means
      // the user typed the weight in. Resetting it here was #1277.
      final ingredientSumG = r.ingredients.fold<double>(
        0,
        (sum, i) => sum + i.convertedAmountG,
      );
      emit(
        state.copyWith(
          id: isDuplicate ? IdGenerator.getUniqueID() : r.id,
          name: r.name,
          description: r.description,
          servingsCount: r.servingsCount,
          ingredients: r.ingredients,
          totalWeightG: r.totalWeightG,
          totalWeightOverridden: r.totalWeightG > 0 &&
              (r.totalWeightG - ingredientSumG).abs() > 0.001,
          aggregatedNutrimentsPer100: r.aggregatedNutrimentsPer100,
          isExistingRecipe: !isDuplicate,
          tags: r.tags,
          // Duplicates start without an image — the photo is tied to the
          // original recipe id and copying it isn't worth the disk churn
          // here. The user can attach a fresh photo to the new recipe.
          imagePath: isDuplicate ? null : r.imagePath,
          clearImagePath: isDuplicate ? true : (r.imagePath == null),
        ),
      );
      _recompute(emit);
      _loadedState = state;
    }
    final id = state.id;
    _image = id == null
        ? null
        : UserImageEdit(
            kind: UserImageKind.recipe,
            ownerId: id,
            stored: state.imagePath,
          );
  }

  void _onUpdateName(
    UpdateNameEvent event,
    Emitter<RecipeBuilderState> emit,
  ) {
    emit(state.copyWith(name: event.name));
  }

  void _onUpdateDescription(
    UpdateDescriptionEvent event,
    Emitter<RecipeBuilderState> emit,
  ) {
    emit(state.copyWith(description: event.description));
  }

  void _onUpdateServings(
    UpdateServingsCountEvent event,
    Emitter<RecipeBuilderState> emit,
  ) {
    emit(
      state.copyWith(
        servingsCount: event.servingsCount,
        clearServingsCount: event.servingsCount == null,
      ),
    );
  }

  void _onAddIngredient(
    AddIngredientEvent event,
    Emitter<RecipeBuilderState> emit,
  ) {
    final convertedG = _computeUseCase.convertAmountToGrams(
          amount: event.amount,
          unit: event.unit,
          servingQuantityG: event.meal.scalableServingQuantity,
        ) ??
        0;
    final newIngredient = RecipeIngredientEntity(
      snapshotMeal: event.meal,
      amount: event.amount,
      unit: event.unit,
      convertedAmountG: convertedG,
    );
    emit(
      state.copyWith(ingredients: [...state.ingredients, newIngredient]),
    );
    _recompute(emit);
  }

  void _onUpdateIngredient(
    UpdateIngredientEvent event,
    Emitter<RecipeBuilderState> emit,
  ) {
    if (event.index < 0 || event.index >= state.ingredients.length) return;
    final old = state.ingredients[event.index];
    // Confirmed as it was. The stored weight stays, since it can be one the
    // amount no longer gives: shares used to round amounts to one decimal.
    // A stored 0 g is no such weight; it is worked out again.
    if (event.amount == old.amount &&
        event.unit == old.unit &&
        old.convertedAmountG > 0) {
      return;
    }
    final convertedG = _computeUseCase.convertAmountToGrams(
          amount: event.amount,
          unit: event.unit,
          // Recipes imported from a share were stored without it.
          servingQuantityG:
              old.snapshotMeal.scalableServingQuantity ??
              RecipeIngredientEntity.servingWeightOf(
                amount: old.amount,
                unit: old.unit,
                convertedAmountG: old.convertedAmountG,
              ),
        ) ??
        0;
    final updated = old.copyWith(
      amount: event.amount,
      unit: event.unit,
      convertedAmountG: convertedG,
    );
    final newList = List<RecipeIngredientEntity>.from(state.ingredients);
    newList[event.index] = updated;
    emit(state.copyWith(ingredients: newList));
    _recompute(emit);
  }

  void _onRemoveIngredient(
    RemoveIngredientEvent event,
    Emitter<RecipeBuilderState> emit,
  ) {
    if (event.index < 0 || event.index >= state.ingredients.length) return;
    final newList = List<RecipeIngredientEntity>.from(state.ingredients)
      ..removeAt(event.index);
    emit(state.copyWith(ingredients: newList));
    _recompute(emit);
  }

  void _onUpdateTotalWeight(
    UpdateTotalWeightEvent event,
    Emitter<RecipeBuilderState> emit,
  ) {
    emit(
      state.copyWith(
        totalWeightG: event.totalWeightG,
        totalWeightOverridden: true,
      ),
    );
    _recompute(emit);
  }

  void _onResetTotalWeight(
    ResetTotalWeightEvent event,
    Emitter<RecipeBuilderState> emit,
  ) {
    emit(state.copyWith(totalWeightOverridden: false));
    _recompute(emit);
  }

  void _recompute(Emitter<RecipeBuilderState> emit) {
    final result = _computeUseCase.compute(
      state.ingredients,
      totalWeightOverride:
          state.totalWeightOverridden ? state.totalWeightG : null,
    );
    emit(
      state.copyWith(
        // A typed weight stays: without ingredients the result is always 0.
        totalWeightG: state.totalWeightOverridden ? null : result.totalWeightG,
        aggregatedNutrimentsPer100: result.perHundredG,
      ),
    );
  }

  Future<void> _onSave(
    SaveRecipeEvent event,
    Emitter<RecipeBuilderState> emit,
  ) async {
    // A second tap on Save can land before the rebuild that removes the
    // button, and the recipe would be written twice.
    if (state.isSaving || state.didSave) return;
    final trimmedName = state.name.trim();
    // Drops the last error. The same one twice in a row would be an equal
    // state, which is not emitted, and the second Save would say nothing.
    emit(state.copyWith());
    if (trimmedName.isEmpty) {
      emit(state.copyWith(saveError: SaveError.nameRequired));
      return;
    }
    if (state.ingredients.isEmpty) {
      emit(state.copyWith(saveError: SaveError.needsIngredients));
      return;
    }
    if (state.totalWeightG <= 0) {
      emit(state.copyWith(saveError: SaveError.invalidTotalWeight));
      return;
    }

    emit(state.copyWith(isSaving: true));
    try {
      final now = DateTime.now();
      Future<void> store(String? imagePath) => _saveUseCase.save(
        RecipeEntity(
          id: state.id ?? IdGenerator.getUniqueID(),
          name: trimmedName,
          description: state.description?.trim().isEmpty ?? true
              ? null
              : state.description?.trim(),
          ingredients: state.ingredients,
          totalWeightG: state.totalWeightG,
          aggregatedNutrimentsPer100: state.aggregatedNutrimentsPer100,
          createdAt: state.isExistingRecipe ? now : now,
          updatedAt: now,
          servingsCount: state.servingsCount,
          tags: state.tags,
          imagePath: imagePath,
        ),
        totalWeightOverridden: state.totalWeightOverridden,
      );
      final image = _image;
      await (image == null ? store(null) : image.save(store));
      emit(state.copyWith(isSaving: false, didSave: true));
    } catch (e) {
      emit(
        state.copyWith(
          isSaving: false,
          saveError: SaveError.unknown,
          errorMessage: e.toString(),
        ),
      );
    }
  }
}
