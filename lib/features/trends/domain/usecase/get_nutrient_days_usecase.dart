import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/trends/domain/entity/nutrient_day_entity.dart';

class GetNutrientDaysUsecase {
  final IntakeRepository _intakeRepository;

  GetNutrientDaysUsecase(this._intakeRepository);

  /// The nutrient totals of every day the Diary lists at least one entry on at
  /// [offsetTotalMinutes], by [DayBoundaryCalc.dayKeyOf]. A day without
  /// entries has no key.
  ///
  /// One pass over the entries, whatever the range: asking for each day
  /// separately would go through all of them once per day.
  Future<Map<String, NutrientDayEntity>> getNutrientDays(
    int offsetTotalMinutes,
  ) async {
    final days = <String, NutrientDayEntity>{};
    for (final intake in await _intakeRepository.getAllIntakesDBO()) {
      final key = DayBoundaryCalc.dayKeyOf(
        intake.loggedWallClock,
        offsetTotalMinutes,
      );
      final nutriments = MealNutrimentsEntity.fromMealNutrimentsDBO(
        intake.meal.nutriments,
      );
      (days[key] ??= NutrientDayEntity()).addEntry((nutrient) {
        final per100 = nutrient.per100(nutriments);
        // The Diary panel's formula, so both show the same total.
        return per100 == null ? null : intake.amount * per100 / 100;
      });
    }
    return days;
  }
}
