import 'package:opennutritracker/core/data/repository/waist_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/waist_log_entity.dart';

class DeleteWaistLogUsecase {
  final WaistLogRepository _repository;

  DeleteWaistLogUsecase(this._repository);

  Future<void> deleteEntry(WaistLogEntity entry) =>
      _repository.deleteEntry(entry.day);
}
