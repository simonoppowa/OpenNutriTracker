import 'package:opennutritracker/core/data/repository/body_fat_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';

/// Records the body fat percentage of a day, replacing one already there.
///
/// Unlike a weight reading it changes nothing else: neither the calorie goal
/// nor the profile reads it (#1287).
class AddBodyFatLogUsecase {
  final BodyFatLogRepository _repository;

  AddBodyFatLogUsecase(this._repository);

  Future<void> addEntry(BodyFatLogEntity entry) => _repository.addEntry(entry);
}
