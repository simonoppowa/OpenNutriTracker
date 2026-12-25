import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

/// Takes back an entry that was just logged: the entry and its share of the
/// day's totals.
class UndoLoggedIntakeUsecase {
  final IntakeRepository _intakeRepository;
  final AddTrackedDayUsecase _addTrackedDayUsecase;

  UndoLoggedIntakeUsecase(this._intakeRepository, this._addTrackedDayUsecase);

  /// The entry is read again first, so an entry deleted meanwhile is not
  /// taken off the totals twice and one that was changed goes with its
  /// current amount. Does nothing once the profile of [startedOn] is no
  /// longer the active one. Returns whether an entry was removed.
  Future<bool> undo(String intakeId, {required ProfileStamp startedOn}) async {
    final undone = await withTrackedDayLockOnProfile(() async {
      final intake = await _intakeRepository.getIntakeById(intakeId);
      if (intake == null) return false;
      await _intakeRepository.deleteIntake(intake);
      await _addTrackedDayUsecase.removeDayCaloriesTracked(
        intake.dateTime,
        intake.totalKcal,
      );
      await _addTrackedDayUsecase.removeDayMacrosTracked(
        intake.dateTime,
        carbsTracked: intake.totalCarbsGram,
        fatTracked: intake.totalFatsGram,
        proteinTracked: intake.totalProteinsGram,
      );
      return true;
    }, startedOn: startedOn);
    return undone ?? false;
  }
}
