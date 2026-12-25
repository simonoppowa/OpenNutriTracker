import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

enum ActivityLogOutcome {
  saved,

  /// The entry is in the diary, but raising the day's goal by it failed
  /// part-way. It counts as saved: logging it again would double it.
  savedWithoutGoal,

  /// Nothing was stored, so it can be tried again.
  failed,
}

/// Logs several activities of one day, each on its own: one that fails does
/// not stop the others, and the caller learns which did (#1757).
///
/// The entries carry their ids in, and an id already in the diary is not
/// written again. So a retry with the same entries cannot double one, even
/// when the first attempt broke off after storing it.
class LogDescribedActivitiesUsecase {
  final _log = Logger('LogDescribedActivitiesUsecase');

  final LogUserActivityUsecase _logUserActivityUsecase;
  final UserActivityRepository _userActivityRepository;

  LogDescribedActivitiesUsecase(
    this._logUserActivityUsecase,
    this._userActivityRepository,
  );

  /// The outcome per activity id. When the profile was switched before the
  /// write could start, nothing is written and every outcome is
  /// [ActivityLogOutcome.failed].
  Future<Map<String, ActivityLogOutcome>> logActivities(
    List<UserActivityEntity> activities, {
    required DateTime day,
  }) async {
    final outcomes = await withTrackedDayLockOnProfile(() async {
      final result = <String, ActivityLogOutcome>{};
      // One after the other: the day's goal is read, raised and written.
      for (final activity in activities) {
        result[activity.id] = await _logOne(activity, day);
      }
      return result;
    });
    return outcomes ??
        {for (final a in activities) a.id: ActivityLogOutcome.failed};
  }

  Future<ActivityLogOutcome> _logOne(
    UserActivityEntity activity,
    DateTime day,
  ) async {
    try {
      if (await _isStored(activity.id)) {
        return ActivityLogOutcome.savedWithoutGoal;
      }
      await _logUserActivityUsecase.logActivity(activity, day: day);
      return ActivityLogOutcome.saved;
    } catch (e, stackTrace) {
      _log.severe('Logging a described activity failed', e, stackTrace);
      try {
        if (await _isStored(activity.id)) {
          return ActivityLogOutcome.savedWithoutGoal;
        }
      } catch (e, stackTrace) {
        // Unknown. A retry looks again before it writes.
        _log.severe('Looking for the activity failed', e, stackTrace);
      }
      return ActivityLogOutcome.failed;
    }
  }

  Future<bool> _isStored(String id) async =>
      (await _userActivityRepository.getAllUserActivityDBO()).any(
        (dbo) => dbo.id == id,
      );
}
