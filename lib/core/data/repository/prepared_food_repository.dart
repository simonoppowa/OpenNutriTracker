import 'package:collection/collection.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/prepared_food_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/prepared_food_dbo.dart';
import 'package:opennutritracker/core/domain/entity/prepared_food_entity.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

/// Prepared food of the active profile (#745).
///
/// What is left is worked out from the diary each time: the portions cooked,
/// less the amounts of the entries logged from them. Deleting such an entry
/// therefore puts its portion back, and changing its amount changes the rest.
///
/// Callers that write hold the tracked-day lock, which excludes a profile
/// switch and another write in between.
class PreparedFoodRepository {
  final PreparedFoodDataSource _preparedFoodDataSource;
  final IntakeDataSource _intakeDataSource;

  /// How long food that is used up is kept, so that deleting one of its
  /// entries can still put the portion back.
  static const keepUsedUpFor = Duration(days: 30);

  PreparedFoodRepository(this._preparedFoodDataSource, this._intakeDataSource);

  Future<void> addPreparedFood(
    MealEntity meal, {
    required double portions,
    required double portionSize,
  }) async {
    if (!_isAmount(portions) || !_isAmount(portionSize)) {
      throw ArgumentError('Portions and portion size must be above zero');
    }
    await _preparedFoodDataSource.put(
      PreparedFoodDBO(
        id: IdGenerator.getUniqueID(),
        meal: MealDBO.fromMealEntity(meal),
        portions: portions,
        portionSize: portionSize,
        preparedAt: DateTime.now(),
      ),
    );
  }

  /// Everything with portions left, the oldest first.
  Future<List<PreparedFoodEntity>> getPreparedFood() async {
    final intakes = await _intakesById();
    return [
      for (final food in _preparedFoodDataSource.getAll().sortedBy(
        (food) => food.preparedAt,
      ))
        if (_portionsLeft(food, intakes) case final left
            when left >= PreparedFoodEntity.portionTolerance)
          PreparedFoodEntity(
            id: food.id,
            meal: MealEntity.fromMealDBO(food.meal),
            portionsLeft: left,
            portionSize: food.portionSize,
          ),
    ];
  }

  /// Names [intakeId] as an entry logged from the food [id]. Call it before
  /// the entry is stored: until then the id counts for nothing, so a failure
  /// on either side of this write leaves the portions as they were.
  ///
  /// Throws when fewer than [portions] are left, which happens when the list
  /// on screen is older than another entry logged from the same food.
  Future<void> linkIntake(
    String id,
    String intakeId, {
    required double portions,
  }) async {
    final food = _preparedFoodDataSource.get(id);
    if (food == null) throw StateError('Prepared food $id does not exist');
    final left = _portionsLeft(food, await _intakesById());
    if (portions > left + PreparedFoodEntity.portionTolerance) {
      throw StateError('Only $left of $portions portions are left');
    }
    await _preparedFoodDataSource.put(
      food.copyWith(intakeIds: [...food.intakeIds, intakeId]),
    );
  }

  /// Names [toIntakeId] as well wherever [fromIntakeId] is named: moving an
  /// entry to another meal stores it anew and deletes the old one. Call it
  /// before either, so the portion stays eaten.
  Future<void> followMovedIntake(String fromIntakeId, String toIntakeId) async {
    for (final food in _preparedFoodDataSource.getAll()) {
      if (!food.intakeIds.contains(fromIntakeId)) continue;
      await _preparedFoodDataSource.put(
        food.copyWith(intakeIds: [...food.intakeIds, toIntakeId]),
      );
    }
  }

  /// Keeps the portions eaten as [intakeIds] counted as eaten although those
  /// entries are about to be deleted. For a deletion that is not about the
  /// portions, such as deleting a custom meal with all its entries.
  Future<void> keepPortionsEaten(Set<String> intakeIds) async {
    final intakes = await _intakesById();
    for (final food in _preparedFoodDataSource.getAll()) {
      final going = food.intakeIds.where(intakeIds.contains).toSet();
      if (going.isEmpty) continue;
      await _preparedFoodDataSource.put(
        food.copyWith(
          intakeIds: [
            for (final id in food.intakeIds)
              if (!going.contains(id)) id,
          ],
          portionsWithoutEntry:
              food.portionsWithoutEntry +
              _portionsIn(going, food.portionSize, intakes),
        ),
      );
    }
  }

  /// Takes the food off the list and returns a call that puts it back, or
  /// null when it was not there. Diary entries stay.
  Future<Future<void> Function()?> removePreparedFood(String id) async {
    final food = _preparedFoodDataSource.get(id);
    if (food == null) return null;
    await _preparedFoodDataSource.delete(id);
    return () => _preparedFoodDataSource.put(food.copyWith());
  }

  /// Deletes food that was used up more than [keepUsedUpFor] ago.
  Future<void> deleteLongUsedUp() async {
    final intakes = await _intakesById();
    final cutoff = DateTime.now().subtract(keepUsedUpFor);
    for (final food in _preparedFoodDataSource.getAll()) {
      if (_portionsLeft(food, intakes) >= PreparedFoodEntity.portionTolerance) {
        continue;
      }
      final eatenRecently = food.intakeIds.any(
        (id) => intakes[id]?.dateTime.isAfter(cutoff) ?? false,
      );
      if (!eatenRecently) await _preparedFoodDataSource.delete(food.id);
    }
  }

  static bool _isAmount(double value) => value.isFinite && value > 0;

  Future<Map<String, IntakeDBO>> _intakesById() async => {
    for (final intake in await _intakeDataSource.getAllIntakes())
      intake.id: intake,
  };

  static double _portionsLeft(
    PreparedFoodDBO food,
    Map<String, IntakeDBO> intakes,
  ) =>
      food.portions -
      food.portionsWithoutEntry -
      _portionsIn(food.intakeIds, food.portionSize, intakes);

  static double _portionsIn(
    Iterable<String> intakeIds,
    double portionSize,
    Map<String, IntakeDBO> intakes,
  ) => intakeIds.map((id) => (intakes[id]?.amount ?? 0) / portionSize).sum;
}
