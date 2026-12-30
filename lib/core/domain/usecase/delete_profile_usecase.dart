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

  /// Removes the address and token of the profile's Mealie server (#503),
  /// which are in the platform keystore too.
  final Future<void> Function(ProfileEntity profile)? _forgetMealieConnection;

  DeleteProfileUsecase(
    this._profileRepository,
    this._hiveDBProvider,
    this._switchProfileUsecase, {
    CalorieWidgetStore? calorieWidgetStore,
    NotificationService? notificationService,
    Future<void> Function(ProfileEntity profile)? stopAutoExport,
    Future<void> Function(ProfileEntity profile)? forgetDailyTotals,
    Future<void> Function(ProfileEntity profile)? forgetMealieConnection,
  }) : _calorieWidgetStore = calorieWidgetStore ?? HomeWidgetCalorieStore(),
       _notificationService = notificationService ?? NotificationService(),
       _stopAutoExport = stopAutoExport,
       _forgetDailyTotals = forgetDailyTotals,
       _forgetMealieConnection = forgetMealieConnection;

  /// Removes [profile] and its entire box-set from disk.
  ///
  /// Refuses to delete the last remaining profile. If the profile being
  /// deleted is the active one, switches to another first so its boxes are
  /// closed before they are dropped — Hive cannot delete an open box.
  Future<void> deleteProfile(ProfileEntity profile) async {
    final all = _profileRepository.getAllProfiles();
    if (all.length <= 1) {
      throw StateError('Cannot delete the last remaining profile.');
    }

    // First, so that a keystore that fails leaves a profile the user can
    // delete again rather than a secret nobody can reach.
    await _forgetDailyTotals?.call(profile);
    await _forgetMealieConnection?.call(profile);

    await _stopAutoExport?.call(profile);
    if (_hiveDBProvider.activeProfileId == profile.id) {
      final fallback = all.firstWhere((p) => p.id != profile.id);
      await _switchProfileUsecase.switchProfile(fallback);
      // The home-screen widgets still show the profile being deleted, and
      // the screen that would refresh them may be closed by now.
      try {
        await _calorieWidgetStore.clear();
      } catch (_) {
        // A widget plugin failing must not keep the profile.
      }
    }

    await _cancelFastingAlarm(profile.boxSuffix);
    await _hiveDBProvider.deleteProfileBoxes(profile.boxSuffix);
    final imagePath = profile.imagePath;
    if (imagePath != null) {
      await UserImageStorage.delete(imagePath);
    }
    await _profileRepository.deleteProfile(profile.id);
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
