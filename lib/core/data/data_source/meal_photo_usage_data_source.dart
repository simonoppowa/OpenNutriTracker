import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// Tells whether a stored photo is still shown somewhere other than the
/// recipe it belongs to.
class MealPhotoUsageDataSource {
  final HiveDBProvider _db;

  MealPhotoUsageDataSource(this._db);

  /// Whether a diary entry or a favourite of any profile carries
  /// [imagePath]. Recipes are shared by every profile while each has its own
  /// diary and favourites, so all of them are asked. Run it under the
  /// tracked-day lock, which excludes a profile switch.
  Future<bool> isUsedByAnyEntry(String imagePath) async {
    bool inIntakes(Box<IntakeDBO> box) =>
        box.values.any((intake) => intake.meal.localImagePath == imagePath);
    bool inFavourites(Box<FavouriteMealDBO> box) =>
        box.values.any((fav) => fav.meal.localImagePath == imagePath);

    if (inIntakes(_db.intakeBox) || inFavourites(_db.favouriteMealBox)) {
      return true;
    }
    for (final profile in _db.profileBox.values) {
      if (profile.id == _db.activeProfileId) continue;
      final suffix = profile.boxSuffix;
      if (await _ask(HiveDBProvider.intakeBoxName, suffix, inIntakes) ||
          await _ask(
            HiveDBProvider.favouriteMealBoxName,
            suffix,
            inFavourites,
          )) {
        return true;
      }
    }
    return false;
  }

  Future<bool> _ask<T>(
    String boxName,
    String suffix,
    bool Function(Box<T>) test,
  ) async {
    final box = await _db.openScopedBox<T>(boxName, suffix);
    try {
      return test(box);
    } finally {
      await _db.closeScopedBox<T>(boxName, suffix);
    }
  }
}
