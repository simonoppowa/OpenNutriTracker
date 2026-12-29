import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

/// Finds a profile that onboarding can return to when it is cancelled.
class GetOtherFinishedProfileUsecase {
  static final _log = Logger('GetOtherFinishedProfileUsecase');

  final ProfileRepository _profileRepository;
  final HiveDBProvider _hiveDBProvider;

  GetOtherFinishedProfileUsecase(this._profileRepository, this._hiveDBProvider);

  /// The first profile, in the order the app lists them, that has finished
  /// onboarding and is not active. One whose data cannot be read is skipped.
  ///
  /// Under the tracked-day lock, which excludes a profile switch, so none of
  /// the boxes closed here can have become the active profile's.
  Future<ProfileEntity?> getOtherFinishedProfile() =>
      withTrackedDayLock(() async {
        for (final profile in _profileRepository.getAllProfiles()) {
          if (profile.id == _hiveDBProvider.activeProfileId) continue;
          try {
            if (await _hasUserData(profile)) return profile;
          } catch (error, stackTrace) {
            _log.warning(
              'Could not tell whether a profile is set up',
              error,
              stackTrace,
            );
          }
        }
        return null;
      });

  Future<bool> _hasUserData(ProfileEntity profile) async {
    const name = HiveDBProvider.userBoxName;
    final suffix = profile.boxSuffix;
    final box = await _hiveDBProvider.openScopedBox<UserDBO>(name, suffix);
    try {
      return box.isNotEmpty;
    } finally {
      await _hiveDBProvider.closeScopedBox<UserDBO>(name, suffix);
    }
  }
}
