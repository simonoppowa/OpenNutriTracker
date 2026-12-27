import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

class DeleteWeightLogUsecase {
  final WeightLogRepository _weightLogRepository;
  final ExportWeightsToHealthUsecase? _exportToHealth;

  /// [exportToHealth] is null only in tests that are not about it.
  DeleteWeightLogUsecase(
    this._weightLogRepository, {
    ExportWeightsToHealthUsecase? exportToHealth,
  }) : _exportToHealth = exportToHealth;

  /// Deletes the stored row [entry] was read from: the one filed under
  /// [WeightLogEntity.filedDay]. Its [WeightLogEntity.date] can show a
  /// neighbouring day after a time-zone change, and deleting by that would
  /// miss the row or remove the neighbour's (#1418). An entry not read from
  /// the log falls back to its date.
  Future<void> deleteEntry(WeightLogEntity entry) async {
    final startedOn = ProfileStamp.now();
    await _weightLogRepository.deleteEntry(entry.filedDay ?? entry.date);
    await _exportToHealth?.weightDeleted(entry, startedOn: startedOn);
  }
}
