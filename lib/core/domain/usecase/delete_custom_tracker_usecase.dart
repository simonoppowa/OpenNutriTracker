import 'package:opennutritracker/core/data/repository/custom_tracker_repository.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';

/// Deletes a custom tracker with everything logged on it.
class DeleteCustomTrackerUsecase {
  final CustomTrackerRepository _repository;

  DeleteCustomTrackerUsecase(this._repository);

  Future<void> delete(CustomTrackerEntity tracker) =>
      _repository.deleteTracker(tracker.id);
}
