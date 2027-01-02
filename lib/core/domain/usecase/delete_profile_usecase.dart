import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/dbo/fasting_session_dbo.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:synchronized/synchronized.dart';

class DeleteProfileUsecase {
  static final _log = Logger('DeleteProfileUsecase');

  final ProfileRepository _profileRepository;
  final HiveDBProvider _hiveDBProvider;
  final SwitchProfileUsecase _switchProfileUsecase;
  final CalorieWidgetStore _calorieWidgetStore;
  final NotificationService _notificationService;

  /// Switches off the profile's automatic export while its boxes still say
  /// which folder it used (#1356). Must not throw.
  final Future<void> Function(ProfileEntity profile)? _stopAutoExport;

  /// Removes the address and secret the profile sends its daily totals with
  /// (#1674). They are in the platform keystore, not in the profile's boxes.
  final Future<void> Function(ProfileEntity profile)? _forgetDailyTotals;

  /// Removes what the profile of this id exported to the health store and
  /// says whether all of it is gone.
  final Future<bool> Function(String profileId)? _clearHealthExport;

  /// Drops what was logged for the profile of this id on the water widget and
  /// is not in its diary yet (#532).
  final Future<void> Function(String profileId)? _clearQueuedWater;

  DeleteProfileUsecase(
    this._profileRepository,
    this._hiveDBProvider,
    this._switchProfileUsecase, {
    CalorieWidgetStore? calorieWidgetStore,
    NotificationService? notificationService,
    Future<void> Function(ProfileEntity profile)? stopAutoExport,
    Future<void> Function(ProfileEntity profile)? forgetDailyTotals,
    Future<bool> Function(String profileId)? clearHealthExport,
    Future<void> Function(String profileId)? clearQueuedWater,
  }) : _calorieWidgetStore = calorieWidgetStore ?? HomeWidgetCalorieStore(),
       _notificationService = notificationService ?? NotificationService(),
       _stopAutoExport = stopAutoExport,
       _forgetDailyTotals = forgetDailyTotals,
       _clearHealthExport = clearHealthExport,
       _clearQueuedWater = clearQueuedWater;

  /// One deletion at a time: two at once would each count the other's
  /// profile as the one that remains.
  final _deletions = Lock();

  /// Removes [profile] and its entire box-set from disk.
  ///
  /// Refuses to delete the last remaining profile, and does nothing for one
  /// that is gone already. If the profile being deleted is the active one,
  /// switches to another first so its boxes are closed before they are
  /// dropped — Hive cannot delete an open box.
  ///
  /// Returns false when meals and water it exported may still be in the
  /// health store, which the user then has to remove there. That never stops
  /// the deletion.
  Future<bool> deleteProfile(ProfileEntity profile) =>
      _deletions.synchronized(() => _deleteProfile(profile));

  Future<bool> _deleteProfile(ProfileEntity profile) async {
    if (_remainingWithout(profile) == null) return true;

    // First, so that a keystore that fails leaves a profile the user can
    // delete again rather than a secret nobody can reach.
    await _forgetDailyTotals?.call(profile);

    await _stopAutoExport?.call(profile);

    // Before the switch: the profile switched to may export its own diary,
    // and would be writing days this is still clearing.
    final exportCleared = await _clearHealthExport?.call(profile.id) ?? true;

    // Clearing can take seconds, so who is left and who is active is read
    // again. The switch takes the tracked-day lock itself, after it has let
    // the outgoing profile's work finish, so it runs before the lock is taken
    // here; one that lands in between is undone the same way.
    while (true) {
      final remaining = _remainingWithout(profile);
      if (remaining == null) return exportCleared;
      if (_hiveDBProvider.activeProfileId == profile.id) {
        await _leaveFor(remaining.first);
      }
      final deleted = await withTrackedDayLock(() async {
        if (_remainingWithout(profile) == null) return true;
        if (_hiveDBProvider.activeProfileId == profile.id) return false;
        await _cancelFastingAlarm(profile.boxSuffix);
        await _hiveDBProvider.deleteProfileBoxes(profile.boxSuffix);
        final imagePath = profile.imagePath;
        if (imagePath != null) {
          await UserImageStorage.delete(imagePath);
        }
        await _profileRepository.deleteProfile(profile.id);
        try {
          await _clearQueuedWater?.call(profile.id);
        } catch (error, stackTrace) {
          // The next booking drops what belongs to no profile.
          _log.warning('Could not clear the queued water', error, stackTrace);
        }
        return true;
      });
      if (deleted) return exportCleared;
    }
  }

  Future<void> _leaveFor(ProfileEntity fallback) async {
    await _switchProfileUsecase.switchProfile(fallback);
    // The home-screen widgets still show the profile being deleted, and
    // the screen that would refresh them may be closed by now.
    try {
      await _calorieWidgetStore.clear();
    } catch (_) {
      // A widget plugin failing must not keep the profile.
    }
  }

  /// The profiles left once [profile] is deleted, or null if it no longer
  /// exists. Throws if there would be none.
  List<ProfileEntity>? _remainingWithout(ProfileEntity profile) {
    final all = _profileRepository.getAllProfiles();
    final remaining = [
      for (final other in all)
        if (other.id != profile.id) other,
    ];
    if (remaining.length == all.length) return null;
    if (remaining.isEmpty) {
      throw StateError('Cannot delete the last remaining profile.');
    }
    return remaining;
  }

  /// Cancels the alarm for a fast of the profile being deleted. The app has a
  /// single fasting alarm, so one set for another profile's fast is left
  /// alone. Runs while the box that says whose it is still exists; the profile
  /// is not active by then, so that box is closed. A failure must not stop the
  /// deletion.
  Future<void> _cancelFastingAlarm(String boxSuffix) async {
    try {
      final sessionIds = await withTrackedDayLock(() async {
        final box = await _hiveDBProvider.openScopedBox<FastingSessionDBO>(
          HiveDBProvider.fastingBoxName,
          boxSuffix,
        );
        try {
          return {for (final session in box.values) session.id};
        } finally {
          await _hiveDBProvider.closeScopedBox<FastingSessionDBO>(
            HiveDBProvider.fastingBoxName,
            boxSuffix,
          );
        }
      });
      await _notificationService.cancelFastingCompleteOf(sessionIds);
    } catch (error, stackTrace) {
      _log.warning('Could not cancel the fasting alarm', error, stackTrace);
    }
  }
}
