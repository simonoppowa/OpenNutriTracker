import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

/// Takes back an intake that was just logged, from its confirmation (#1677).
class UndoIntakeUsecase {
  final GetIntakeUsecase _getIntakeUsecase;
  final DeleteIntakeUsecase _deleteIntakeUsecase;
  final AddTrackedDayUsecase _addTrackedDayUsecase;

  UndoIntakeUsecase(
    this._getIntakeUsecase,
    this._deleteIntakeUsecase,
    this._addTrackedDayUsecase,
  );

  /// Deletes the intake [intakeId] and takes it off the totals of [day], the
  /// day it was logged with. Completes with false when there was nothing to
  /// take back.
  ///
  /// The confirmation stays up while the user goes on, so the intake is read
  /// again here: one deleted in the meantime must not come off the day twice,
  /// and one whose amount was changed comes off with the new amount. After a
  /// profile switch since [loggedOn], the other profile is left alone. When
  /// taking it back fails, the entry and the totals stay as they were.
  Future<bool> undoIntake(
    String intakeId,
    DateTime day, {
    required ProfileStamp loggedOn,
  }) async {
    final undone = await withTrackedDayLockOnProfile(
      () => _addTrackedDayUsecase.changeEntryOnDay(day, () async {
        final intake = await _getIntakeUsecase.getIntakeById(intakeId);
        if (intake == null) return false;
        await _deleteIntakeUsecase.deleteIntake(intake);
        await _addTrackedDayUsecase.removeDayCaloriesTracked(
          day,
          intake.totalKcal,
        );
        await _addTrackedDayUsecase.removeDayMacrosTracked(
          day,
          carbsTracked: intake.totalCarbsGram,
          fatTracked: intake.totalFatsGram,
          proteinTracked: intake.totalProteinsGram,
        );
        return true;
      }, intakeId: intakeId),
      startedOn: loggedOn,
    );
    return undone ?? false;
  }
}
