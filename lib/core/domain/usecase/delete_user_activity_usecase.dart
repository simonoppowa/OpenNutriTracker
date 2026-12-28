import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';

class DeleteUserActivityUsecase {
  final UserActivityRepository _userActivityRepository;
  final ConfigRepository _configRepository;

  DeleteUserActivityUsecase(
    this._userActivityRepository,
    this._configRepository,
  );

  /// Deletes [activityEntity] and returns the row that was on file, or null
  /// when it was already gone.
  ///
  /// The caller takes the energy of the returned row back from its day, not
  /// that of [activityEntity]: the workout import can have corrected the row,
  /// and the day with it, since the screen drew it.
  Future<UserActivityEntity?> deleteUserActivity(
    UserActivityEntity activityEntity,
  ) async {
    final stored = await _userActivityRepository.getUserActivityById(
      activityEntity.id,
    );
    await _userActivityRepository.deleteUserActivity(activityEntity);
    final externalId = activityEntity.externalId;
    if (externalId != null) {
      // The importer dedupes against the activities on file, and its window
      // deliberately overlaps the last one — so a deleted workout would be
      // read again and filed again. Remember that this record is unwanted.
      //
      // The activity's date is the workout's own start time, which is what
      // lets the tombstone be dropped once that workout falls outside any
      // window a future import will ask for (#768).
      await _configRepository.addConfigHealthDeletedWorkout(
        externalId,
        activityEntity.date,
      );
    }
    return stored;
  }
}
