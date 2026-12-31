import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/prepared_food_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/prepared_food_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/prepared_food_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/scoped_hive_db_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';

/// Runs a change to a custom meal's diary entries on the profiles that are
/// not active (#1421).
///
/// The custom-meal library is shared by every profile, while each logs its
/// own entries, so deleting or merging a meal has to reach the entries the
/// other profiles logged with it too. Each such profile's diary is opened
/// scoped, the way [SendIntakeToProfilesUsecase] does, and its rows are
/// first brought in line with its entries, so the totals [action] adjusts
/// are keyed by the current day boundary.
class OtherProfileDiariesUsecase {
  final HiveDBProvider _db;

  OtherProfileDiariesUsecase(this._db);

  /// Runs [onActive], which changes the active profile, then calls [action]
  /// with the intake repository, tracked-day usecase and prepared food (#745)
  /// of every other profile that logged the custom meal known as [mealKey]
  /// (`meal.code ?? meal.name`), or that has a day with a wrong total, as an
  /// earlier try can leave behind.
  ///
  /// Every other profile's boxes are opened before [onActive] runs, so a
  /// profile that cannot be read stops the change before anything is
  /// written, as in `IntakeDataSource.moveCustomMealInEveryProfile`. That
  /// includes the favourites, which a delete or merge rewrites in every
  /// profile, and the tracked days, which tell whether a total is wrong. A
  /// profile with no entry of the meal and no wrong total has nothing to
  /// change, so the rest of its boxes stay closed and cannot stop it.
  ///
  /// Each profile's rows, the active one's included, are brought in line
  /// with its entries before they are changed, so running a delete or merge
  /// again after it failed part-way leaves the totals right.
  ///
  /// Runs under the tracked-day lock, which excludes a profile switch, so
  /// the active profile stays the same throughout.
  Future<void> forEachLoggingCustomMeal(
    String mealKey,
    Future<void> Function(
      IntakeRepository intakeRepository,
      AddTrackedDayUsecase addTrackedDayUsecase,
      PreparedFoodRepository preparedFoodRepository,
    )
    action, {
    required Future<void> Function() onActive,
  }) => withTrackedDayLock(() async {
    final opened = <Future<void> Function()>[];
    try {
      final diaries = [
        for (final profile in _db.profileBox.values.toList())
          if (profile.id != _db.activeProfileId)
            await _open(profile.boxSuffix, mealKey, opened),
      ];
      // An earlier try may have changed an entry and failed before its day's
      // total followed. The entry no longer names the meal, so only summing
      // the day again corrects it.
      await ensureTrackedDaysMatchEntries(_db, ConfigDataSource(_db));
      await onActive();
      for (final diary in diaries.nonNulls) {
        await ensureTrackedDaysMatchEntries(diary, ConfigDataSource(diary));
        await action(
          IntakeRepository(IntakeDataSource(diary)),
          AddTrackedDayUsecase(
            TrackedDayRepository(TrackedDayDataSource(diary)),
          ),
          PreparedFoodRepository(
            PreparedFoodDataSource(diary),
            IntakeDataSource(diary),
          ),
        );
      }
    } finally {
      await Future.wait([for (final close in opened) close()]);
    }
  });

  /// Opens the boxes of the profile with [suffix] that a change to the meal
  /// known as [mealKey] writes, adding what closes each to [opened]. Returns
  /// its diary, or null when it has no entry of the meal and no wrong total.
  Future<HiveDBProvider?> _open(
    String suffix,
    String mealKey,
    List<Future<void> Function()> opened,
  ) async {
    Future<Box<E>> open<E>(String baseName) async {
      final box = await _db.openScopedBox<E>(baseName, suffix);
      opened.add(() => _db.closeScopedBox<E>(baseName, suffix));
      return box;
    }

    final intakeBox = await open<IntakeDBO>(HiveDBProvider.intakeBoxName);
    await open<FavouriteMealDBO>(HiveDBProvider.favouriteMealBoxName);
    final logged = intakeBox.values.any(
      (dbo) =>
          dbo.meal.source == MealSourceDBO.custom &&
          (dbo.meal.code ?? dbo.meal.name) == mealKey,
    );
    final trackedDayBox = await open<TrackedDayDBO>(
      HiveDBProvider.trackedDayBoxName,
    );
    // Not on [logged] alone: an earlier try may have changed the profile's
    // only entry of the meal and failed before the day's total followed.
    if (!logged &&
        trackedDayTotalsMatch(
          intakeBox.values,
          trackedDayBox.toMap(),
          ConfigDataSource(_db),
        )) {
      return null;
    }

    return ScopedHiveDBProvider(
      intakeBox: intakeBox,
      trackedDayBox: trackedDayBox,
      userBox: await open<UserDBO>(HiveDBProvider.userBoxName),
      configBox: await open<ConfigDBO>(HiveDBProvider.configBoxName),
      userActivityBox: await open<UserActivityDBO>(
        HiveDBProvider.userActivityBoxName,
      ),
      preparedFoodBox: await open<PreparedFoodDBO>(
        HiveDBProvider.preparedFoodBoxName,
      ),
      // App config is shared, so the real global box passes through.
      appConfigBox: _db.appConfigBox,
    );
  }
}
