import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/calc/met_calc.dart';

class UpdateUserActivityUsecase {
  final UserActivityRepository _userActivityRepository;
  final GetUserUsecase _getUserUsecase;

  UpdateUserActivityUsecase(this._userActivityRepository, this._getUserUsecase);

  /// [shown] as it is on file now. The workout import can have corrected its
  /// energy, and its day's goals, since the screen drew it, so an edit has to
  /// start from this row for the day to end up right.
  Future<UserActivityEntity> currentActivity(UserActivityEntity shown) async =>
      await _userActivityRepository.getUserActivityById(shown.id) ?? shown;

  /// Updates a logged activity. For most activities [newValue] is the new
  /// duration in minutes, and burned kcal is scaled with it. For the
  /// Custom activity type (#70) [newValue] is the new kcal figure the user
  /// entered directly — the duration they may have logged with it is kept,
  /// and the kcal is stored on both [burnedKcal] (so daily aggregation keeps
  /// working unchanged) and [userKcal] (so the next edit prefills the exact
  /// value they typed).
  ///
  /// An imported workout ([UserActivityEntity.externalId] set) is the third
  /// case: its kcal is what the device measured, scaled by the user's credit
  /// multiplier, and a MET recompute would throw that measurement away for a
  /// formula estimate. Its credit is scaled with the duration instead.
  Future<UserActivityEntity?> updateUserActivity(
    UserActivityEntity activity,
    double newValue,
  ) async {
    if (activity.physicalActivityEntity.isCustom) {
      return _userActivityRepository.updateUserActivity(
        activity.id,
        // An imported workout gives its duration up: 0 is how
        // `ImportWorkoutsUsecase` sees that the user edited it.
        activity.externalId == null ? activity.duration : 0.0,
        newValue,
        userKcal: newValue,
      );
    }
    if (activity.externalId != null) {
      // Proportional to the duration the user just corrected: half the time
      // credits half the calories. sourceReportedKcal is deliberately left
      // alone — the device reported what it reported, whatever the user
      // later says the session's length was.
      final oldDuration = activity.duration;
      final newBurnedKcal = oldDuration > 0
          ? activity.burnedKcal * (newValue / oldDuration)
          : activity.burnedKcal;
      return _userActivityRepository.updateUserActivity(
        activity.id,
        newValue,
        newBurnedKcal,
        // Kept in step with burnedKcal the way the importer writes them, so
        // the next edit still prefills a measured figure rather than a MET
        // one.
        userKcal: newBurnedKcal,
      );
    }
    // The stored kcal hold the weight and the MET value of the day it was
    // logged. Working them out anew would put today's weight in their place.
    final kcalPerMinute = activity.burnedKcal / activity.duration;
    if (kcalPerMinute > 0 && kcalPerMinute.isFinite) {
      return _userActivityRepository.updateUserActivity(
        activity.id,
        newValue,
        activity.burnedKcal * (newValue / activity.duration),
      );
    }
    // No duration or no kcal on file, so there is nothing to scale.
    final user = await _getUserUsecase.getUserData();
    final newBurnedKcal = METCalc.getTotalBurnedKcal(
      user,
      activity.physicalActivityEntity,
      newValue,
    );
    return _userActivityRepository.updateUserActivity(
      activity.id,
      newValue,
      // Without a weight (#1754) there is nothing to work them out from.
      newBurnedKcal ?? activity.burnedKcal,
    );
  }
}
