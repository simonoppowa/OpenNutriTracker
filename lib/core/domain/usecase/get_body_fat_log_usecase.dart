import 'package:opennutritracker/core/data/repository/body_fat_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';

class GetBodyFatLogUsecase {
  final BodyFatLogRepository _repository;

  GetBodyFatLogUsecase(this._repository);

  Future<List<BodyFatLogEntity>> getAllEntries() => _repository.getAllEntries();
}
