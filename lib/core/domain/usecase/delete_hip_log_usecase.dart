import 'package:opennutritracker/core/data/repository/hip_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/hip_log_entity.dart';

class DeleteHipLogUsecase {
  final HipLogRepository _repository;

  DeleteHipLogUsecase(this._repository);

  Future<void> deleteEntry(HipLogEntity entry) =>
      _repository.deleteEntry(entry.day);
}
