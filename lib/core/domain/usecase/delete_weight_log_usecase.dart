import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

class DeleteWeightLogUsecase {
  final WeightLogRepository _weightLogRepository;
  final UserRepository _userRepository;
  final ExportDiaryToHealthUsecase? _healthExport;

  /// [healthExport] is null only in tests that are not about it.
  DeleteWeightLogUsecase(
    this._weightLogRepository,
    this._userRepository, {
    ExportDiaryToHealthUsecase? healthExport,
  }) : _healthExport = healthExport;

  /// Deletes the stored row [entry] was read from: the one filed under
  /// [WeightLogEntity.filedDay]. Its [WeightLogEntity.date] can show a
  /// neighbouring day after a time-zone change, and deleting by that would
  /// miss the row or remove the neighbour's (#1418). An entry not read from
  /// the log falls back to its date.
  ///
  /// Adding today's reading sets the user's current weight (see
  /// `AddWeightLogUsecase`), so deleting it sets the weight back to the
  /// newest reading left; otherwise the kcal goal and BMI keep a reading
  /// the log no longer has. A reading dated in the future is not one to go
  /// back to. With no reading left, the weight stays.
  ///
  /// The weight is saved before the row goes: if that save fails, the row
  /// is still there to delete again.
  Future<void> deleteEntry(WeightLogEntity entry) async {
    final startedOn = ProfileStamp.now();
    final filed = (entry.filedDay ?? entry.date).toParsedDay();
    final now = DateTime.now();
    final today = now.toParsedDay();
    // Either day counts: after a time-zone change the reading saved as
    // today's can be filed under, or show, a neighbouring day.
    if (filed == today || entry.date.toParsedDay() == today) {
      final left = (await _weightLogRepository.getAllEntries()).where(
        (e) =>
            (e.filedDay ?? e.date).toParsedDay() != filed &&
            !e.date.isAfter(now),
      );
      if (left.isNotEmpty) {
        final newest = left.reduce((a, b) => a.date.isAfter(b.date) ? a : b);
        final user = await _userRepository.getUserData();
        user.weightKG = newest.weightKg;
        await _userRepository.updateUserData(user);
      }
    }

    await _weightLogRepository.deleteEntry(entry.filedDay ?? entry.date);
    await _healthExport?.weightRemoved(
      entry.filedDay ?? entry.date,
      startedOn: startedOn,
    );
  }
}
