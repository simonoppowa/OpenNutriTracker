import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/water_widget_queue.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Moves the water logged on the home-screen widget into the diary (#532).
///
/// A tap leaves the queue only after its entry is stored, and the entry is
/// stored under the tap's own id. If the app is closed in between, the next
/// run stores the same entry again instead of a second one.
class BookQueuedWaterUsecase {
  static final _log = Logger('BookQueuedWaterUsecase');

  final WaterWidgetQueue _queue;
  final AddWaterIntakeUsecase _addWaterIntake;
  final HiveDBProvider _hiveDBProvider;

  /// Taps stored by this run of the app. One that could not be taken off the
  /// queue must not come back after the user has undone it.
  final _stored = <String>{};

  BookQueuedWaterUsecase(
    this._queue,
    this._addWaterIntake,
    this._hiveDBProvider,
  );

  /// The profile whose taps [book] stores.
  String get profileId => _hiveDBProvider.activeProfileId;

  /// Stores what was tapped for the active profile and says whether the diary
  /// changed. Taps for another profile wait until that one is active, and
  /// those of a deleted profile are dropped. A tap that cannot be stored
  /// stays queued for the next run.
  Future<bool> book() async {
    // Without the lock, which every other write would have to wait for.
    if ((await _queue.read()).isEmpty) return false;
    return await withTrackedDayLockOnProfile(_bookActiveProfile) ?? false;
  }

  Future<bool> _bookActiveProfile() async {
    var changed = false;
    final done = <String>[];
    // Read again: another run or a wipe may have held the lock until now.
    for (final water in await _queue.read()) {
      if (water.profileId == profileId) {
        if (!_stored.contains(water.id)) {
          try {
            await _addWaterIntake.addEntry(
              WaterIntakeEntity(
                id: water.id,
                dateTime: water.tappedAt,
                amountMl: water.amountMl,
                loggedUtcOffsetMinutes: water.utcOffsetMinutes,
              ),
            );
          } catch (error, stackTrace) {
            _report('Could not store water from the widget', error, stackTrace);
            continue;
          }
          _stored.add(water.id);
          changed = true;
        }
      } else if (_hiveDBProvider.profileBox.containsKey(water.profileId)) {
        continue;
      }
      done.add(water.id);
    }
    try {
      await _queue.remove(done);
    } catch (error, stackTrace) {
      _report('Could not clear the widget queue', error, stackTrace);
    }
    return changed;
  }

  void _report(String message, Object error, StackTrace stackTrace) {
    _log.severe(message, error, stackTrace);
    Sentry.captureException(error, stackTrace: stackTrace);
  }
}
