import 'package:opennutritracker/core/data/repository/waist_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/waist_log_entity.dart';

class GetWaistLogUsecase {
  final WaistLogRepository _repository;

  GetWaistLogUsecase(this._repository);

  /// Every measurement, the newest day first.
  Future<List<WaistLogEntity>> getAllEntries() async =>
      (await _repository.getAllEntries())
        ..sort((a, b) => b.day.compareTo(a.day));
}
