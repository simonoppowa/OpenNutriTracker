import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/utils/calc/serving_step_calc.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

/// Adds one serving to a logged food, or takes one off, and moves its day's
/// totals along (#1300).
class StepIntakeServingUsecase {
  final _log = Logger('StepIntakeServingUsecase');
  final IntakeRepository _intakeRepository;
  final TrackedDayRepository _trackedDayRepository;

  StepIntakeServingUsecase(this._intakeRepository, this._trackedDayRepository);

  /// Does nothing when the entry is gone, has no step, is down to its last
  /// serving, or a profile switch overtook the tap.
  ///
  /// The step is taken from the stored amount, read under the lock, and not
  /// from the one on screen: of two quick taps the second can come before
  /// the row shows the first, and would write the same amount again.
  Future<void> step(String intakeId, {required bool add}) =>
      withTrackedDayLockOnProfile(() async {
        final intake = await _intakeRepository.getIntakeById(intakeId);
        if (intake == null) return;
        final amount = ServingStepCalc.amountAfter(intake, add: add);
        if (amount == null) return;

        // The row the entry is counted on. Not "today": Home can still show
        // the day before when the tap comes just after midnight.
        final day = intake.dateTime;
        final before = await _trackedDayRepository.getTrackedDay(day);
        try {
          final updated = await _intakeRepository.updateIntake(intakeId, {
            'amount': amount,
          });
          if (updated == null) return;
          await _addToDay(day, intake, updated);
        } catch (_) {
          await _rollBack(intake, before);
          rethrow;
        }
      });

  /// Adds the difference to the day's totals; negative for a smaller amount.
  Future<void> _addToDay(
    DateTime day,
    IntakeEntity old,
    IntakeEntity updated,
  ) async {
    await _trackedDayRepository.addDayTrackedCalories(
      day,
      updated.totalKcal - old.totalKcal,
    );
    await _trackedDayRepository.addDayMacrosTracked(
      day,
      carbsTracked: updated.totalCarbsGram - old.totalCarbsGram,
      fatTracked: updated.totalFatsGram - old.totalFatsGram,
      proteinTracked: updated.totalProteinsGram - old.totalProteinsGram,
    );
  }

  /// Puts the amount and the totals back after a failed write, so that the
  /// next tap does not add a second serving to a half-saved one. Best effort:
  /// the caller gets the original error either way.
  Future<void> _rollBack(IntakeEntity intake, TrackedDayEntity? before) async {
    try {
      try {
        await _intakeRepository.updateIntake(intake.id, {
          'amount': intake.amount,
        });
      } finally {
        // Also when the amount could not be put back.
        if (before != null) {
          await _trackedDayRepository.reconcileDayTracked(
            intake.dateTime,
            before.caloriesTracked,
            before.carbsTracked ?? 0,
            before.fatTracked ?? 0,
            before.proteinTracked ?? 0,
          );
        }
      }
    } catch (e, st) {
      _log.severe('Rolling back a failed serving step failed', e, st);
    }
  }
}
