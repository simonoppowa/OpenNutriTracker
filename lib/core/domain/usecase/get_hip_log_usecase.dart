import 'package:opennutritracker/core/data/repository/hip_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/hip_log_entity.dart';

class GetHipLogUsecase {
  final HipLogRepository _repository;

  GetHipLogUsecase(this._repository);

  /// Every measurement, the newest day first.
  Future<List<HipLogEntity>> getAllEntries() async =>
      (await _repository.getAllEntries())
        ..sort((a, b) => b.day.compareTo(a.day));
}
