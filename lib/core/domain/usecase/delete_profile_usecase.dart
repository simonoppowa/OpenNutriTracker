import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:synchronized/synchronized.dart';

class DeleteProfileUsecase {
  final ProfileRepository _profileRepository;
  final HiveDBProvider _hiveDBProvider;
  final SwitchProfileUsecase _switchProfileUsecase;

  /// Removes what the profile of this id exported to the health store and
  /// says whether all of it is gone.
  final Future<bool> Function(String profileId)? _clearHealthExport;

  DeleteProfileUsecase(
    this._profileRepository,
    this._hiveDBProvider,
    this._switchProfileUsecase, {
    Future<bool> Function(String profileId)? clearHealthExport,
  }) : _clearHealthExport = clearHealthExport;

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
  Future<bool> deleteProfile(ProfileEntity profile) => _deletions.synchronized(
    () async {
      if (_remainingWithout(profile) == null) return true;

      // Before the switch: the profile switched to may export its own
      // diary, and would be writing days this is still clearing.
      final exportCleared = await _clearHealthExport?.call(profile.id) ?? true;

      // Clearing can take seconds, so who is left and who is active is
      // read again, under the lock that every switch takes.
      await withTrackedDayLock(() async {
        final remaining = _remainingWithout(profile);
        if (remaining == null) return;
        if (_hiveDBProvider.activeProfileId == profile.id) {
          await _switchProfileUsecase.switchProfile(remaining.first);
        }
        await _hiveDBProvider.deleteProfileBoxes(profile.boxSuffix);
        final imagePath = profile.imagePath;
        if (imagePath != null) {
          await UserImageStorage.delete(imagePath);
        }
        await _profileRepository.deleteProfile(profile.id);
      });
      return exportCleared;
    },
  );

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
}
