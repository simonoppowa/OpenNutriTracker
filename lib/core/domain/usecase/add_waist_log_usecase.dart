import 'package:opennutritracker/core/data/repository/waist_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/waist_log_entity.dart';

/// Records the waist circumference of a day, replacing one already there.
///
/// Unlike a weight reading it changes nothing else: only the waist-to-height
/// ratio on the profile is worked out from it, never a goal (#1629).
class AddWaistLogUsecase {
  final WaistLogRepository _repository;

  AddWaistLogUsecase(this._repository);

  Future<void> addEntry(WaistLogEntity entry) => _repository.addEntry(entry);
}
