import 'dart:math';

import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';

/// What taking a custom meal's edit over to its diary entries would change,
/// for the question the editor asks before it does.
class LoggedMealUpdate {
  /// How many entries would change.
  final int count;

  /// How many would change but stay as logged, because they were measured in
  /// another unit than the meal is now, such as g and ml.
  final int otherUnitCount;

  /// Whether one of the entries that would change was logged in servings of
  /// another size than the meal has now.
  final bool servingChanged;

  /// Whether there are other profiles, whose entries stay as logged.
  final bool hasOtherProfiles;

  /// The profile the entries were counted in, to hand to
  /// [UpdateLoggedMealUsecase.apply].
  final ProfileStamp startedOn;

  const LoggedMealUpdate({
    required this.count,
    required this.otherUnitCount,
    required this.servingChanged,
    required this.hasOtherProfiles,
    required this.startedOn,
  });
}

/// Gives the diary entries already logged with a custom meal the values it
/// was edited to (#1467).
///
/// An entry keeps a copy of its meal as it was when logged, so an edit
/// leaves past entries alone. This replaces that copy, for whoever asks for
/// it; the entry keeps its amount, unit, date and meal type.
///
/// Three rules decide which entries it touches, and how:
///
///  * **Only the active profile's.** The custom-meal library is shared, but
///    a diary is its owner's, and changing past days in someone else's from
///    here would be invisible to them. They get the same offer when they
///    save the meal in their own profile.
///  * **An entry keeps its weight.** The app stores `IntakeDBO.amount` in
///    grams or millilitres whatever unit it was typed in, so an entry logged
///    as one 50 g serving stays 50 g when the serving becomes 80 g.
///  * **Units are not converted.** An entry in g is left alone when the meal
///    is now in ml, and the other way round: its 100 g would read as 100 ml.
///    "g/ml" goes with both, unless the entry was weighed in one of them. An
///    entry from a pasted import can hold its amount in any unit at all
///    ("5 oz", "1 can"), and is always left alone. So is an entry counted in
///    servings when the meal now has a weight, and one with a weight when
///    the meal has none any more (#1751): nothing converts the one amount
///    into the other.
///
/// Every entry is compared with the meal as it is now, not with the version
/// before the last edit, so entries logged before several edits are all
/// found, and an offer that was declined or failed comes back on the next
/// save.
class UpdateLoggedMealUsecase {
  final _log = Logger('UpdateLoggedMealUsecase');
  final IntakeRepository _intakeRepository;
  final ConfigDataSource _configDataSource;
  final HiveDBProvider _db;

  UpdateLoggedMealUsecase(
    this._intakeRepository,
    this._configDataSource,
    this._db,
  );

  /// Counts what [apply] would change for [meal]. Changes nothing.
  Future<LoggedMealUpdate> preview(MealEntity meal) async {
    final startedOn = ProfileStamp.now();
    final now = MealDBO.fromMealEntity(meal);
    final key = _keyOf(now);
    var count = 0;
    var otherUnitCount = 0;
    var servingChanged = false;
    if (key != null) {
      for (final intake in await _intakeRepository.getAllIntakesDBO()) {
        final logged = intake.meal;
        if (logged.source != MealSourceDBO.custom ||
            (logged.code ?? logged.name) != key ||
            !_differs(logged, now)) {
          continue;
        }
        if (!_keepsItsWeight(intake, now)) {
          otherUnitCount++;
          continue;
        }
        count++;
        servingChanged |=
            intake.unit == UnitDropdownItem.serving.toString() &&
            MealEntity.fromMealDBO(logged).scalableServingQuantity !=
                meal.scalableServingQuantity;
      }
    }
    return LoggedMealUpdate(
      count: count,
      otherUnitCount: otherUnitCount,
      servingChanged: servingChanged,
      hasOtherProfiles: _db.profileBox.length > 1,
      startedOn: startedOn,
    );
  }

  /// Gives the entries [preview] counted for [meal] its values and brings
  /// the totals of their days in line. Returns how many entries changed, or
  /// null, having changed nothing, when the profile is no longer the one
  /// [startedOn] was taken on.
  ///
  /// All or nothing: the entries are written in one batch, and the totals
  /// are not adjusted by a difference but summed from the entries again, so
  /// a failed write is undone by putting the entries back and summing once
  /// more. Should that fail too, the totals are still right after the next
  /// start, which sums them the same way.
  Future<int?> apply(MealEntity meal, {required ProfileStamp startedOn}) =>
      withTrackedDayLockOnProfile(() async {
        final now = MealDBO.fromMealEntity(meal);
        final key = _keyOf(now);
        if (key == null) return 0;
        final replaced = await _intakeRepository.replaceCustomMealOnIntakes(
          mealKey: key,
          toMeal: now,
          where: (intake) =>
              _differs(intake.meal, now) && _keepsItsWeight(intake, now),
        );
        if (replaced.count == 0) return 0;
        try {
          await ensureTrackedDaysMatchEntries(_db, _configDataSource);
        } catch (_) {
          await _undo(replaced.undo);
          rethrow;
        }
        return replaced.count;
      }, startedOn: startedOn);

  /// Best effort: the caller gets the error that made it necessary. The
  /// totals are summed again even when the entries could not be put back, so
  /// they match whichever entries are stored.
  Future<void> _undo(Future<void> Function() putEntriesBack) async {
    try {
      await putEntriesBack();
    } catch (e, st) {
      _log.severe('Could not put back the logged entries', e, st);
    }
    try {
      await ensureTrackedDaysMatchEntries(_db, _configDataSource);
    } catch (e, st) {
      _log.severe('Could not sum the day totals again', e, st);
    }
  }

  /// What the entries of [meal] are known by, or null when it is not a
  /// custom meal: recipes and database foods keep their entries as logged.
  static String? _keyOf(MealDBO meal) =>
      meal.source == MealSourceDBO.custom ? meal.code ?? meal.name : null;

  /// Whether the Diary shows [logged] differently from [now]: its name,
  /// brand, unit or any nutrient. A new serving or package size or photo is
  /// taken over with those, but changes nothing about an entry by itself, so
  /// it is no reason to ask. Nor is a nutrient going from unset to 0, which
  /// the simple form does to every field left blank, nor the rounding error
  /// left by its way from 100 g to one serving and back (#1751).
  static bool _differs(MealDBO logged, MealDBO now) {
    if (logged.name != now.name ||
        (logged.brands ?? '') != (now.brands ?? '') ||
        _unitOf(logged) != _unitOf(now)) {
      return true;
    }
    final before = logged.nutriments.toJson();
    final after = now.nutriments.toJson();
    return after.keys.any((nutrient) {
      final num a = before[nutrient] ?? 0;
      final num b = after[nutrient] ?? 0;
      // Negated, so that a stored NaN or infinity (#1254) differs too.
      return a != b && !((a - b).abs() <= 1e-9 * min(a.abs(), b.abs()));
    });
  }

  /// The unit as the editor's selector shows it, which has "g/ml" for
  /// anything but the other two.
  static String _unitOf(MealDBO meal) =>
      const {'g', 'ml'}.contains(meal.mealUnit) ? meal.mealUnit! : 'g/ml';

  /// Whether the amount of [intake] means the same with [now] as its meal.
  static bool _keepsItsWeight(IntakeDBO intake, MealDBO now) {
    final loggedUnit = intake.meal.mealUnit;
    if (!const {'g', 'ml', 'g/ml', 'gml', '', null}.contains(loggedUnit)) {
      return false;
    }
    final countsServings = MealEntity.fromMealDBO(now).isCountedInServings;
    if (MealEntity.fromMealDBO(intake.meal).isCountedInServings !=
        countsServings) {
      return false;
    }
    if (countsServings) return true;
    // A "g/ml" meal does not say which of the two was measured; the unit
    // picked when logging does, except for a serving.
    final measuredIn = const {'g', 'ml'}.contains(loggedUnit)
        ? loggedUnit
        : intake.unit;
    return switch (now.mealUnit) {
      'g' => !MealEntity.liquidUnits.contains(measuredIn),
      'ml' => !MealEntity.solidUnits.contains(measuredIn),
      _ => true,
    };
  }
}
