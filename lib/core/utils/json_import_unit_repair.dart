import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/json_import_units.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

final _log = Logger('JsonImportUnitRepair');

/// Applies [JsonImportUnits] to what the JSON import stored before it
/// converted units itself.
///
/// An entry's amount and its food change together, so its energy, and with it
/// the total of its day, stays what it was. That holds for an entry logged
/// from such a food with too much energy as well: its day already counted it,
/// and nothing tells it from an entry whose amount was edited on purpose.
///
/// A unit the app cannot place is left as it is, see `stored` there.
///
/// Recipes are left alone. An ingredient typed as "4 g" may have been a way
/// around this very bug, so there is no telling which of them are wrong.
class JsonImportUnitRepair {
  /// The same [meal] when there is nothing to convert.
  static MealDBO repairMeal(MealDBO meal) {
    final converted = JsonImportUnits.convert(
      MealEntity.fromMealDBO(meal),
      stored: true,
    );
    return converted == null ? meal : MealDBO.fromMealEntity(converted.meal);
  }

  /// The same [intake] when there is nothing to convert.
  static IntakeDBO repairIntake(IntakeDBO intake) {
    final converted = JsonImportUnits.convert(
      MealEntity.fromMealDBO(intake.meal),
      stored: true,
    );
    if (converted == null) return intake;
    return IntakeDBO(
      id: intake.id,
      unit: converted.unit,
      amount: intake.amount * converted.perPasted,
      type: intake.type,
      meal: MealDBO.fromMealEntity(converted.meal),
      dateTime: intake.dateTime,
      loggedUtcOffsetMinutes: intake.loggedUtcOffsetMinutes,
      extraMeal: intake.extraMeal,
    );
  }

  /// The same [favourite] when there is nothing to convert.
  static FavouriteMealDBO repairFavourite(FavouriteMealDBO favourite) {
    final meal = repairMeal(favourite.meal);
    return identical(meal, favourite.meal)
        ? favourite
        : FavouriteMealDBO(meal: meal, addedAt: favourite.addedAt);
  }

  static Future<int> _repairBox<T>(Box<T> box, T Function(T) repair) async {
    final repaired = <dynamic, T>{};
    for (final entry in box.toMap().entries) {
      final fixed = repair(entry.value);
      if (!identical(fixed, entry.value)) repaired[entry.key] = fixed;
    }
    if (repaired.isNotEmpty) await box.putAll(repaired);
    return repaired.length;
  }
}

/// Runs the repair over the active profile's diary and favourites and the
/// shared saved foods. Called on every profile activation, like
/// `ensureOffMicronutrientsRepaired`; with nothing left to repair it writes
/// nothing. A backup is repaired on the way in by `ImportDataUsecase`.
Future<void> ensureJsonImportUnitsRepaired(HiveDBProvider db) async {
  final intakes = await JsonImportUnitRepair._repairBox(
    db.intakeBox,
    JsonImportUnitRepair.repairIntake,
  );
  final custom = await JsonImportUnitRepair._repairBox(
    db.customMealBox,
    JsonImportUnitRepair.repairMeal,
  );
  final favourites = await JsonImportUnitRepair._repairBox(
    db.favouriteMealBox,
    JsonImportUnitRepair.repairFavourite,
  );
  if (intakes + custom + favourites > 0) {
    _log.info(
      'Converted the units of JSON-imported foods on $intakes intakes, '
      '$custom saved meals and $favourites favourites',
    );
  }
}
