import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';

/// Deletes several intakes of one day as one step: all of them with their
/// share of the day's totals, or none.
///
/// Run it under the tracked-day lock, so nothing sees the totals lowered
/// before the entries are gone.
class DeleteIntakesUsecase {
  static final _log = Logger('DeleteIntakesUsecase');

  final IntakeRepository _intakeRepository;
  final TrackedDayRepository _trackedDayRepository;

  DeleteIntakesUsecase(this._intakeRepository, this._trackedDayRepository);

  /// Deletes [intakes], all listed on [day].
  ///
  /// The totals are lowered by what is on file and not by [intakes]: an
  /// entry can have been edited or deleted since the screen drew it. Copies
  /// that share an id (#1357) are deleted together, so each one counts.
  ///
  /// The totals go first because they can be put back exactly; the entries
  /// follow in one write, so there is never an entry to restore.
  Future<void> deleteIntakes(List<IntakeEntity> intakes, DateTime day) async {
    final ids = {for (final intake in intakes) intake.id};
    final stored = [
      for (final dbo in await _intakeRepository.getAllIntakesDBO())
        if (ids.contains(dbo.id)) IntakeEntity.fromIntakeDBO(dbo),
    ];
    if (stored.isEmpty) return;

    final before = await _trackedDayRepository.getTrackedDay(day);
    double without(double? total, double Function(IntakeEntity) of) =>
        stored.fold(total ?? 0, (left, intake) => left - of(intake));
    try {
      if (before != null) {
        await _trackedDayRepository.reconcileDayTracked(
          day,
          without(before.caloriesTracked, (intake) => intake.totalKcal),
          without(before.carbsTracked, (intake) => intake.totalCarbsGram),
          without(before.fatTracked, (intake) => intake.totalFatsGram),
          without(before.proteinTracked, (intake) => intake.totalProteinsGram),
        );
      }
      await _intakeRepository.deleteIntakes(ids);
    } catch (_) {
      if (before != null) {
        try {
          await _trackedDayRepository.reconcileDayTracked(
            day,
            before.caloriesTracked,
            before.carbsTracked ?? 0,
            before.fatTracked ?? 0,
            before.proteinTracked ?? 0,
          );
        } catch (e, stackTrace) {
          // The caller still gets the first error, which explains this one.
          _log.severe(
            'Putting back the totals after a failed delete failed',
            e,
            stackTrace,
          );
        }
      }
      rethrow;
    }
  }
}
