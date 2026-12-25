import 'package:opennutritracker/core/data/repository/prepared_food_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/prepared_food_entity.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

/// Logs portions of prepared food for the current moment (#745).
class EatPreparedFoodUsecase {
  final PreparedFoodRepository _preparedFoodRepository;

  /// The app's normal logging: stores the entry and adds it to its day, or
  /// throws with neither done.
  final Future<void> Function(IntakeEntity intake) _logIntake;

  EatPreparedFoodUsecase(this._preparedFoodRepository, this._logIntake);

  /// Returns the new entry's id, or null when the profile of [startedOn] is
  /// no longer the active one. Throws when nothing was logged.
  ///
  /// The entry is linked to the food first and stored second. The portions
  /// count as eaten exactly when the entry is stored, so wherever this stops,
  /// a portion is neither lost nor logged without leaving the list.
  Future<String?> eat(
    PreparedFoodEntity food, {
    required double portions,
    required IntakeTypeEntity type,
    required ProfileStamp startedOn,
  }) => withTrackedDayLockOnProfile(() async {
    final intakeId = IdGenerator.getUniqueID();
    await _preparedFoodRepository.linkIntake(
      food.id,
      intakeId,
      portions: portions,
    );
    await _logIntake(
      IntakeEntity(
        id: intakeId,
        unit: food.portionUnit,
        amount: portions * food.portionSize,
        type: type,
        meal: food.meal,
        dateTime: DateTime.now(),
      ),
    );
    return intakeId;
  }, startedOn: startedOn);
}
