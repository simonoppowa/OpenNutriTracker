import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/logged_day_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';

class GetLoggedDaysUsecase {
  final IntakeRepository _intakeRepository;

  GetLoggedDaysUsecase(this._intakeRepository);

  /// Every day the Diary lists at least one entry on at [offsetTotalMinutes],
  /// by the [DayBoundaryCalc.dayKeyOf] key its tracked-day row is stored
  /// under. A day without entries has no key.
  ///
  /// A recipe counts as one entry with the values it was saved with. It has a
  /// value as soon as one ingredient does, so an ingredient without one
  /// cannot be told from here.
  Future<Map<String, LoggedDayEntity>> getLoggedDays(
    int offsetTotalMinutes,
  ) async {
    final nutrimentsByDay = <String, List<MealNutrimentsDBO>>{};
    for (final intake in await _intakeRepository.getAllIntakesDBO()) {
      final key = DayBoundaryCalc.dayKeyOf(
        intake.loggedWallClock,
        offsetTotalMinutes,
      );
      (nutrimentsByDay[key] ??= []).add(intake.meal.nutriments);
    }
    return nutrimentsByDay.map((key, nutriments) {
      int withValue(double? Function(MealNutrimentsDBO) valueOf) =>
          nutriments.where((n) => valueOf(n)?.isFinite ?? false).length;
      return MapEntry(
        key,
        LoggedDayEntity(
          entries: nutriments.length,
          withEnergy: withValue((n) => n.energyKcal100),
          withCarbs: withValue((n) => n.carbohydrates100),
          withFat: withValue((n) => n.fat100),
          withProtein: withValue((n) => n.proteins100),
        ),
      );
    });
  }
}
