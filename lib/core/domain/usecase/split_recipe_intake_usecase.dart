import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/prepared_food_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

/// What replacing a logged recipe by its ingredients would write (#1264).
class RecipeSplit {
  /// The logged recipe the [entries] stand in for.
  final IntakeEntity original;

  /// One entry per ingredient, in the recipe's order.
  final List<IntakeEntity> entries;

  /// Whether [entries] add up to what [original] holds. False when the
  /// recipe was edited after it was logged, so its ingredients are no longer
  /// the ones the entry was made from.
  final bool keepsNutrition;

  const RecipeSplit({
    required this.original,
    required this.entries,
    required this.keepsNutrition,
  });

  double get totalKcal =>
      entries.fold(0, (total, entry) => total + entry.totalKcal);
}

/// Thrown when a split failed and what it had already written could not all
/// be undone either, so the diary may hold too many entries.
class RecipeSplitNotUndoneException implements Exception {
  const RecipeSplitNotUndoneException();
}

/// Replaces a logged recipe by entries for its ingredients, so the amounts
/// eaten can be adjusted one by one (#1264).
///
/// An entry stores the recipe's nutrition and total weight as they were when
/// it was logged, but not its ingredients. Those can only come from the
/// recipe as it is saved now.
class SplitRecipeIntakeUsecase {
  final _log = Logger('SplitRecipeIntakeUsecase');
  final IntakeRepository _intakeRepository;
  final RecipeRepository _recipeRepository;
  final AddTrackedDayUsecase _addTrackedDayUsecase;
  final GetTrackedDayUsecase _getTrackedDayUsecase;
  final PreparedFoodRepository? _preparedFoodRepository;

  SplitRecipeIntakeUsecase(
    this._intakeRepository,
    this._recipeRepository,
    this._addTrackedDayUsecase,
    this._getTrackedDayUsecase, {
    PreparedFoodRepository? preparedFood,
  }) : _preparedFoodRepository = preparedFood;

  /// Whether [preview] has something to offer for [intake]. Cheap enough to
  /// ask for every entry while a list is built.
  bool canSplit(IntakeEntity intake) =>
      _wholeWeightOf(intake) != null && _ingredientsOf(intake) != null;

  /// The entries that would replace [intake], or null when it cannot be
  /// split: it is not a recipe, the recipe is no longer saved, or the share
  /// of it that was eaten is not known.
  RecipeSplit? preview(IntakeEntity intake) {
    final wholeG = _wholeWeightOf(intake);
    final ingredients = _ingredientsOf(intake);
    if (wholeG == null || ingredients == null) return null;

    final share = intake.amount / wholeG;
    return RecipeSplit(
      original: intake,
      entries: [
        for (final ingredient in ingredients)
          IntakeEntity(
            id: IdGenerator.getUniqueID(),
            unit: _baseUnitOf(ingredient.snapshotMeal),
            amount: ingredient.convertedAmountG * share,
            type: intake.type,
            meal: ingredient.snapshotMeal,
            dateTime: intake.dateTime,
          ),
      ],
      keepsNutrition: _addsUpTo(intake.meal.nutriments, ingredients, wholeG),
    );
  }

  /// Stores [split]'s entries and removes the one they replace. Returns
  /// false, with nothing written, when that entry is no longer stored as it
  /// was previewed or another profile has become active.
  ///
  /// All or nothing: the new entries are stored before the old one goes, and
  /// a failure at any step puts back what was there and is rethrown, or
  /// replaced by a [RecipeSplitNotUndoneException] when that failed too.
  Future<bool> split(RecipeSplit split) async {
    final original = split.original;
    // The entries and the day's row together (#1317).
    final done = await withTrackedDayLockOnProfile(() async {
      final stored = await _intakeRepository.getIntakeById(original.id);
      if (stored != original) return false;

      final before = await _getTrackedDayUsecase.getTrackedDay(
        original.dateTime,
      );
      try {
        await _intakeRepository.upsertAllIntakeDBOs([
          for (final entry in split.entries) IntakeDBO.fromIntakeEntity(entry),
        ]);
        // The food was eaten, so its portion must not come back (#745). Before
        // the delete, which takes away the amount this counts.
        await _preparedFoodRepository?.keepPortionsEaten({original.id});
        await _intakeRepository.deleteIntake(original);
        if (!split.keepsNutrition) await _moveDayTotals(split);
      } catch (e, st) {
        if (!await _rollBack(split, before, e, st)) {
          throw const RecipeSplitNotUndoneException();
        }
        rethrow;
      }
      return true;
    });
    return done ?? false;
  }

  /// Takes the day's totals from the old entry to the new ones.
  Future<void> _moveDayTotals(RecipeSplit split) async {
    final original = split.original;
    double change(double Function(IntakeEntity) of) =>
        split.entries.fold(-of(original), (total, entry) => total + of(entry));

    await _addTrackedDayUsecase.addDayCaloriesTracked(
      original.dateTime,
      change((entry) => entry.totalKcal),
    );
    await _addTrackedDayUsecase.addDayMacrosTracked(
      original.dateTime,
      carbsTracked: change((entry) => entry.totalCarbsGram),
      fatTracked: change((entry) => entry.totalFatsGram),
      proteinTracked: change((entry) => entry.totalProteinsGram),
    );
  }

  /// Puts the old entry back before the new ones go, so that a rollback that
  /// fails as well leaves an entry too many rather than none. Every other step
  /// is tried whatever became of the one before. Returns whether all of them
  /// worked.
  Future<bool> _rollBack(
    RecipeSplit split,
    TrackedDayEntity? before,
    Object error,
    StackTrace stackTrace,
  ) async {
    _log.warning('Splitting a recipe failed; undoing it', error, stackTrace);
    final original = split.original;
    var undone = true;
    Future<bool> attempt(Future<void> Function() step) async {
      try {
        await step();
        return true;
      } catch (e, st) {
        _log.severe('Undoing a failed recipe split failed', e, st);
        return undone = false;
      }
    }

    final restored = await attempt(() async {
      if (await _intakeRepository.getIntakeById(original.id) == null) {
        await _intakeRepository.addIntake(original);
      }
    });
    if (restored) {
      for (final entry in split.entries) {
        await attempt(() => _intakeRepository.deleteIntake(entry));
      }
    }
    if (before != null) {
      await attempt(
        () =>
            _addTrackedDayUsecase.restoreDayTracked(original.dateTime, before),
      );
    }
    return undone;
  }

  /// The weight of the whole recipe as [intake] was logged with it, or null
  /// when the share that was eaten is not known. A cooked weight corrected
  /// later does not change what was eaten.
  static double? _wholeWeightOf(IntakeEntity intake) {
    final wholeG = double.tryParse(intake.meal.mealQuantity ?? '');
    return _isPositive(wholeG) && _isPositive(intake.amount) ? wholeG : null;
  }

  /// The ingredients the logged recipe has now, or null when there are none.
  List<RecipeIngredientEntity>? _ingredientsOf(IntakeEntity intake) {
    final code = intake.meal.code;
    if (intake.meal.source != MealSourceEntity.recipe || code == null) {
      return null;
    }
    final ingredients = _recipeRepository.getRecipeById(code)?.ingredients;
    return ingredients == null || ingredients.isEmpty ? null : ingredients;
  }

  static bool _isPositive(double? value) =>
      value != null && value.isFinite && value > 0;

  /// Entries store grams or millilitres whatever unit they were typed in, so
  /// the new ones name that unit. A food counted in servings has no weight, so
  /// its entries name the serving.
  static String _baseUnitOf(MealEntity meal) {
    if (meal.isCountedInServings) return MealEntity.countedServingUnit;
    if (meal.isLiquid) return 'ml';
    return meal.isSolid ? 'g' : 'g/ml';
  }

  /// Whether [ingredients], as a dish of [wholeG], have the nutrition
  /// [logged] has. Every stored nutrient counts, which `==` on
  /// [MealNutrimentsEntity] does not do.
  static bool _addsUpTo(
    MealNutrimentsEntity logged,
    List<RecipeIngredientEntity> ingredients,
    double wholeG,
  ) {
    Map<String, dynamic> valuesOf(MealNutrimentsEntity nutriments) =>
        MealNutrimentsDBO.fromProductNutrimentsEntity(nutriments).toJson();

    final then = valuesOf(logged);
    final now = valuesOf(
      ComputeRecipeNutritionUseCase()
          .compute(ingredients, totalWeightOverride: wholeG)
          .perHundredG,
    );
    return then.keys.every((nutrient) {
      final a = then[nutrient] as double?;
      final b = now[nutrient] as double?;
      // An entry from an older build lacks the newer nutrients.
      if (a == null && MealNutrimentsDBO.keysNewerThan270.contains(nutrient)) {
        return true;
      }
      if (a == null || b == null) return a == b;
      // Room for the last digits of the sums, not for an edit.
      return (a - b).abs() <= 1e-6 * (1 + a.abs());
    });
  }
}
