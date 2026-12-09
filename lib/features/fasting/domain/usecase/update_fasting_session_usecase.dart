import 'package:opennutritracker/features/fasting/data/repository/fasting_repository.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_session_entity.dart';

/// Updates an existing fasting session (e.g. adjusting start time, target
/// duration, or logging mood and journal notes).
class UpdateFastingSessionUseCase {
  final FastingRepository _repository;

  UpdateFastingSessionUseCase(this._repository);

  Future<FastingSessionEntity> call(FastingSessionEntity updated) async {
    await _repository.updateSession(updated);
    return updated;
  }
}
