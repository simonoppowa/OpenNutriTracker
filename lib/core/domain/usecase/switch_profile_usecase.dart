import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/refresh_today_goals_usecase.dart';
import 'package:opennutritracker/core/utils/config_initializer.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/json_import_unit_repair.dart';
import 'package:opennutritracker/core/utils/off_micronutrient_repair.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';

/// Makes [profile] the active profile: swaps the open box-set, persists
/// the active pointer, and seeds the target's config if it's brand new.
///
/// This is the data-layer half of a switch. Reloading the on-screen BLoCs
/// and routing the user belong to the presentation layer
/// (`ProfileSwitchCoordinator`).
class SwitchProfileUsecase {
  static final _log = Logger('SwitchProfileUsecase');

  final HiveDBProvider _hiveDBProvider;
  final SecureAppStorageProvider _secureAppStorageProvider;
  final ConfigDataSource _configDataSource;
  final Future<TrackedDayGoals> Function()? _currentTrackedDayGoals;
  final RefreshTodayGoalsUsecase? _refreshTodayGoalsUsecase;
  final void Function(Object error, StackTrace stackTrace)? _onNoProfileOpen;

  /// Finishes work on the outgoing profile, before the tracked-day lock is
  /// taken: the automatic export of its last change (#1356) and its waiting
  /// daily totals (#1674).
  final Future<void> Function()? _beforeSwitch;

  SwitchProfileUsecase(
    this._hiveDBProvider,
    this._secureAppStorageProvider,
    this._configDataSource, {
    Future<TrackedDayGoals> Function()? currentTrackedDayGoals,
    RefreshTodayGoalsUsecase? refreshTodayGoalsUsecase,
    Future<void> Function()? beforeSwitch,
    void Function(Object error, StackTrace stackTrace)? onNoProfileOpen,
  }) : _currentTrackedDayGoals = currentTrackedDayGoals,
       _refreshTodayGoalsUsecase = refreshTodayGoalsUsecase,
       _beforeSwitch = beforeSwitch,
       _onNoProfileOpen = onNoProfileOpen;

  /// Held under [withTrackedDayLock] from the box swap to the last repair
  /// (#1317). Data sources resolve their box through the provider on every
  /// call, so a writer paused between storing an entry and adding it to
  /// its row would otherwise resume after the swap and add the outgoing
  /// profile's entry to the incoming profile's row. Waiting for the lock
  /// lets every such writer finish on the profile it started on; UI writes
  /// queued behind this switch are discarded by [withProfileSwitchLock].
  ///
  /// Throws when [profile] cannot be opened, for example because one of its
  /// boxes is damaged. The profile that was active before is active again by
  /// then, and nothing in [profile] was deleted or repaired. Should that one
  /// not open any more either, no profile is: `onNoProfileOpen` is told, and
  /// every read and write of profile data throws until one is opened.
  Future<void> switchProfile(ProfileEntity profile) async {
    await _beforeSwitch?.call();
    await withProfileSwitchLock(() => _switchProfile(profile));
  }

  Future<void> _switchProfile(ProfileEntity profile) async {
    final previousId = _hiveDBProvider.activeProfileId;
    try {
      await _openProfile(profile);
      // Last, so that the next start opens the previous profile if the app is
      // closed before this one is ready.
      await _secureAppStorageProvider.setActiveProfileId(profile.id);
    } catch (_) {
      if (previousId != profile.id) await _returnTo(previousId);
      rethrow;
    }
  }

  Future<void> _returnTo(String profileId) async {
    try {
      final previous = _hiveDBProvider.profileBox.get(profileId);
      if (previous == null) throw StateError('No profile to return to.');
      await _hiveDBProvider.switchProfile(previous.id, previous.boxSuffix);
    } catch (e, stack) {
      _log.severe('No profile could be opened (${e.runtimeType})', e, stack);
      _onNoProfileOpen?.call(e, stack);
      return;
    }
    try {
      // The write that failed may have got through.
      await _secureAppStorageProvider.setActiveProfileId(profileId);
    } catch (e, stack) {
      _log.warning('Could not store the active profile again', e, stack);
    }
  }

  Future<void> _openProfile(ProfileEntity profile) async {
    await _hiveDBProvider.switchProfile(profile.id, profile.boxSuffix);
    await ensureConfigInitialized(_configDataSource);
    // The target's intake log has not been opened since the upgrade if this
    // profile was never active on the new build; repair it before the tab
    // BLoCs reload against it (#1152).
    await ensureOffMicronutrientsRepaired(_hiveDBProvider);
    // Same for foods the JSON import stored per oz, lb or piece.
    await ensureJsonImportUnitsRepaired(_hiveDBProvider);
    // Same reason: a day total this profile took a NaN into on an older
    // build is rebuilt from its intakes before the tabs read it (#1254).
    // And the boundary is app-wide: if it moved while another profile was
    // active, this profile's rows are still keyed by the old one (#1317).
    await ensureTrackedDaysRepaired(
      _hiveDBProvider,
      _configDataSource,
      currentGoals: _currentTrackedDayGoals,
    );
    // That move can also have made another date this profile's logical
    // today, whose row still holds the goals of its own time (#1441). Not
    // tied to the recorded boundary: a copy from another profile may have
    // moved the rows already (`SendIntakeToProfilesUsecase`).
    try {
      await _refreshTodayGoalsUsecase?.refreshTodayGoals();
    } catch (e, stack) {
      // The profile is open; stale goals must not leave the switch half done.
      _log.warning('Could not refresh the goals of today', e, stack);
    }
  }
}
