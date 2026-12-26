import 'package:opennutritracker/core/data/repository/body_fat_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';

class DeleteBodyFatLogUsecase {
  final BodyFatLogRepository _repository;

  DeleteBodyFatLogUsecase(this._repository);

  Future<void> deleteEntry(BodyFatLogEntity entry) =>
      _repository.deleteEntry(entry.day);
}
