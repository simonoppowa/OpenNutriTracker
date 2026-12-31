import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';

class AddTrackedDayUsecase {
  final TrackedDayRepository _trackedDayRepository;

  AddTrackedDayUsecase(this._trackedDayRepository);

  Future<void> updateDayCalorieGoal(DateTime day, double calorieGoal) async {
    await _trackedDayRepository.updateDayCalorieGoal(day, calorieGoal);
  }

  Future<void> increaseDayCalorieGoal(DateTime day, double amount) async {
    await _trackedDayRepository.increaseDayCalorieGoal(day, amount);
  }

  Future<void> reduceDayCalorieGoal(DateTime day, double amount) async {
    await _trackedDayRepository.reduceDayCalorieGoal(day, amount);
  }

  /// Runs [change], which writes the food [intakeId] or the activity
  /// [activityId] and its share of [day], as one step: when any of it fails,
  /// both are put back as they were. Run it under the tracked-day lock, or it
  /// can take another write back too.
  Future<T> changeEntryOnDay<T>(
    DateTime day,
    Future<T> Function() change, {
    String? intakeId,
    String? activityId,
  }) => _trackedDayRepository.changeEntryOnDay(
    day,
    change,
    intakeId: intakeId,
    activityId: activityId,
  );

  Future<bool> hasTrackedDay(DateTime day) async {
    return await _trackedDayRepository.hasTrackedDay(day);
  }

  Future<void> addNewTrackedDay(
    DateTime day,
    double totalKcalGoal,
    double totalCarbsGoal,
    double totalFatGoal,
    double totalProteinGoal,
  ) async {
    return await _trackedDayRepository.addNewTrackedDay(
      day,
      totalKcalGoal,
      totalCarbsGoal,
      totalFatGoal,
      totalProteinGoal,
    );
  }

  /// Creates [day] unless it already exists; an existing day, and whatever
  /// has been tracked on it, is never replaced. Returns whether it created
  /// the day. Use this, not [addNewTrackedDay], after a [hasTrackedDay]
  /// check: the day can be created by another writer in between (#1373).
  Future<bool> addNewTrackedDayIfAbsent(
    DateTime day,
    double totalKcalGoal,
    double totalCarbsGoal,
    double totalFatGoal,
    double totalProteinGoal,
  ) async {
    return await _trackedDayRepository.addNewTrackedDayIfAbsent(
      day,
      totalKcalGoal,
      totalCarbsGoal,
      totalFatGoal,
      totalProteinGoal,
    );
  }

  Future<void> addDayCaloriesTracked(
    DateTime day,
    double caloriesTracked,
  ) async {
    await _trackedDayRepository.addDayTrackedCalories(day, caloriesTracked);
  }

  Future<void> removeDayCaloriesTracked(
    DateTime day,
    double caloriesTracked,
  ) async {
    await _trackedDayRepository.removeDayTrackedCalories(day, caloriesTracked);
  }

  /// Replaces the calorie goal and the macro goals of [day] in one write.
  Future<void> updateDayGoals(
    DateTime day, {
    required double calorieGoal,
    required double carbsGoal,
    required double fatGoal,
    required double proteinGoal,
  }) async {
    await _trackedDayRepository.updateDayMacroGoal(
      day,
      calorieGoal: calorieGoal,
      carbGoal: carbsGoal,
      fatGoal: fatGoal,
      proteinGoal: proteinGoal,
    );
  }

  Future<void> updateDayMacroGoals(
    DateTime day, {
    double? carbsGoal,
    double? fatGoal,
    double? proteinGoal,
  }) async {
    await _trackedDayRepository.updateDayMacroGoal(
      day,
      carbGoal: carbsGoal,
      fatGoal: fatGoal,
      proteinGoal: proteinGoal,
    );
  }

  /// Puts the macro goals of [day] back after a write that failed, unset
  /// goals and the mode they were set in included.
  Future<void> restoreDayMacroGoals(
    DateTime day, {
    required double? carbsGoal,
    required double? fatGoal,
    required double? proteinGoal,
    required bool? inGrams,
  }) async {
    await _trackedDayRepository.restoreDayMacroGoals(
      day,
      carbsGoal: carbsGoal,
      fatGoal: fatGoal,
      proteinGoal: proteinGoal,
      inGrams: inGrams,
    );
  }

  /// Raises the macro goals of [day] by an activity's [burnedKcal], or
  /// lowers them when it is negative. A day whose macro goals were set in
  /// grams keeps them (#642).
  Future<void> addDayActivityMacroGoals(DateTime day, double burnedKcal) async {
    await _trackedDayRepository.addDayActivityMacroGoals(day, burnedKcal);
  }

  Future<void> addDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {
    await _trackedDayRepository.addDayMacrosTracked(
      day,
      carbsTracked: carbsTracked,
      fatTracked: fatTracked,
      proteinTracked: proteinTracked,
    );
  }

  Future<void> removeDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {
    await _trackedDayRepository.removeDayMacrosTracked(
      day,
      carbsTracked: carbsTracked,
      fatTracked: fatTracked,
      proteinTracked: proteinTracked,
    );
  }

  /// #173 (+follow-up): persist user-configured per-nutrient goals for
  /// the day. Each argument is optional; passing null leaves that
  /// nutrient's stored goal alone. Null on disk means "use the default
  /// reference". Covers the original three (fibre / sat fat / sugars)
  /// plus the seven follow-up nutrients (sodium, calcium, iron,
  /// potassium, vitamin D, vitamin B12, magnesium).
  Future<void> updateDayNutrientGoals(
    DateTime day, {
    double? fibreGoal,
    double? satFatGoal,
    double? sugarsGoal,
    double? sodiumGoal,
    double? calciumGoal,
    double? ironGoal,
    double? potassiumGoal,
    double? vitaminDGoal,
    double? vitaminB12Goal,
    double? magnesiumGoal,
    bool clearAll = false,
  }) async {
    await _trackedDayRepository.updateDayNutrientGoals(
      day,
      fibreGoal: fibreGoal,
      satFatGoal: satFatGoal,
      sugarsGoal: sugarsGoal,
      sodiumGoal: sodiumGoal,
      calciumGoal: calciumGoal,
      ironGoal: ironGoal,
      potassiumGoal: potassiumGoal,
      vitaminDGoal: vitaminDGoal,
      vitaminB12Goal: vitaminB12Goal,
      magnesiumGoal: magnesiumGoal,
      clearAll: clearAll,
    );
  }

  /// Overwrite cached tracked values with actual sums to fix stale data (#182)
  Future<void> reconcileDayTracked(DateTime day,
      double calories, double carbs, double fat, double protein) async {
    await _trackedDayRepository.reconcileDayTracked(day, calories, carbs, fat, protein);
  }

  /// Puts the totals of [day] back to what they were in [before], after a
  /// write that failed half-way. Written back whole rather than subtracted: a
  /// save that throws can leave its change in the cached row.
  Future<void> restoreDayTracked(DateTime day, TrackedDayEntity before) =>
      reconcileDayTracked(
        day,
        before.caloriesTracked,
        before.carbsTracked ?? 0,
        before.fatTracked ?? 0,
        before.proteinTracked ?? 0,
      );
}
