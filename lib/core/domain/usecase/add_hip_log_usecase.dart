import 'package:opennutritracker/core/data/repository/hip_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/hip_log_entity.dart';

/// Records the hip circumference of a day, replacing one already there.
///
/// It changes nothing else: only the waist-to-hip ratio on the profile is
/// worked out from it, never a goal (#1629).
class AddHipLogUsecase {
  final HipLogRepository _repository;

  AddHipLogUsecase(this._repository);

  Future<void> addEntry(HipLogEntity entry) => _repository.addEntry(entry);
}
