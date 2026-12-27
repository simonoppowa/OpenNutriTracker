import 'package:opennutritracker/core/data/repository/custom_tracker_repository.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';

enum SaveCustomTrackerResult { saved, nameMissing, nameTaken }

/// Creates a custom tracker, or renames one (#1304).
///
/// A name can be used once: two rows with the same one could not be told
/// apart in the Diary. A tracker keeps its own name in another case or with
/// other spaces around it.
class SaveCustomTrackerUsecase {
  final CustomTrackerRepository _repository;

  SaveCustomTrackerUsecase(this._repository);

  /// Saves [name] and [icon] to [existing], or to a new tracker without one.
  Future<SaveCustomTrackerResult> save({
    required String name,
    required CustomTrackerIcon icon,
    CustomTrackerEntity? existing,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return SaveCustomTrackerResult.nameMissing;
    final taken = _repository.getTrackers().any(
      (other) =>
          other.id != existing?.id &&
          CustomTrackerEntity.isSameName(other.name, trimmed),
    );
    if (taken) return SaveCustomTrackerResult.nameTaken;
    await _repository.saveTracker(
      CustomTrackerEntity(
        id: existing?.id ?? IdGenerator.getUniqueID(),
        name: trimmed,
        icon: icon,
        createdAt: existing?.createdAt ?? DateTime.now(),
      ),
    );
    return SaveCustomTrackerResult.saved;
  }
}
