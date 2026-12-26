import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// Reads the foods the device's other profiles agreed to share (#1250).
///
/// Only foods leave this class. When and how a food was logged is used to
/// order one profile's foods and stays here.
///
/// Nothing is stored for sharing: each profile's own log is read, so a
/// profile that stops sharing or is deleted leaves nothing behind. Opening
/// and decrypting those logs takes time, so what was read is kept in memory.
/// Another profile's log only changes while that profile is active or
/// through a box opened for writing, and both move
/// [HiveDBProvider.otherProfilesRevision].
class SharedRecentFoodsDataSource {
  final _log = Logger('SharedRecentFoodsDataSource');
  final HiveDBProvider _db;

  int? _revision;
  Future<Map<String, List<MealDBO>>>? _foodsByProfile;

  SharedRecentFoodsDataSource(this._db);

  /// Each sharing profile's foods, newest first and without repeats. The
  /// active profile, and profiles that share nothing, are left out.
  Future<List<List<MealDBO>>> getFoodsOfOtherProfiles() async {
    final activeId = _db.activeProfileId;
    final revision = _db.otherProfilesRevision;
    if (_foodsByProfile == null || _revision != revision) {
      _revision = revision;
      _foodsByProfile = _readOtherProfiles();
    }
    final foods = await _foodsByProfile!;
    // Read under one profile, but the user has moved on to another one.
    if (_db.activeProfileId != activeId) return const [];
    return [for (final profile in _db.profileBox.values) ?foods[profile.id]];
  }

  Future<Map<String, List<MealDBO>>> _readOtherProfiles() async {
    final activeId = _db.activeProfileId;
    final foods = <String, List<MealDBO>>{};
    for (final profile in _db.profileBox.values.toList()) {
      if (profile.id == activeId) continue;
      try {
        final shared = await _readProfile(profile);
        if (shared.isNotEmpty) foods[profile.id] = shared;
      } catch (error) {
        // One profile's damaged box must not take Recent from the others.
        _log.warning(
          'Could not read a profile\'s shared foods: ${error.runtimeType}',
        );
      }
    }
    return foods;
  }

  Future<List<MealDBO>> _readProfile(ProfileDBO profile) async {
    // The consent first: without it the log is not even opened.
    final shares = await _db.readScopedBox<ConfigDBO, bool>(
      HiveDBProvider.configBoxName,
      profile.boxSuffix,
      ConfigDataSource.sharesRecentFoods,
    );
    if (shares != true) return const [];

    final foods = await _db.readScopedBox<IntakeDBO, List<MealDBO>>(
      HiveDBProvider.intakeBoxName,
      profile.boxSuffix,
      (box) {
        final intakes = box.values.toList()
          ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
        final seen = <String>{};
        return [
          for (final intake in intakes)
            if (seen.add(intake.meal.code ?? intake.meal.name ?? ''))
              intake.meal,
        ];
      },
    );
    return foods ?? const [];
  }
}
