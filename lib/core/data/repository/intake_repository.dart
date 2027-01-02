import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

class IntakeRepository {
  final IntakeDataSource _intakeDataSource;

  IntakeRepository(this._intakeDataSource);

  /// See [IntakeDataSource.listen].
  void listen(void Function() onChange) => _intakeDataSource.listen(onChange);

  /// See [IntakeDataSource.hasIntakeOn].
  Future<bool> hasIntakeOn(DateTime day, int dayStartMinutes) =>
      _intakeDataSource.hasIntakeOn(day, dayStartMinutes);

  Future<void> addIntake(IntakeEntity intakeEntity) async {
    final intakeDBO = IntakeDBO.fromIntakeEntity(intakeEntity);

    await _intakeDataSource.addIntake(intakeDBO);
  }

  Future<void> upsertAllIntakeDBOs(List<IntakeDBO> intakeDBOs) async {
    await _intakeDataSource.upsertAllIntakes(intakeDBOs);
  }

  Future<void> deleteIntake(IntakeEntity intakeEntity) async {
    await _intakeDataSource.deleteIntakeFromId(intakeEntity.id);
  }

  Future<void> deleteIntakes(Set<String> intakeIds) async {
    await _intakeDataSource.deleteIntakes(intakeIds);
  }

  Future<IntakeEntity?> updateIntake(
    String intakeId,
    Map<String, dynamic> fields,
  ) async {
    var result = await _intakeDataSource.updateIntake(intakeId, fields);
    return result == null ? null : IntakeEntity.fromIntakeDBO(result);
  }

  Future<List<IntakeDBO>> getAllIntakesDBO() async {
    return await _intakeDataSource.getAllIntakes();
  }

  /// See [IntakeDataSource.getExtraMealNames].
  Future<List<String>> getExtraMealNames() =>
      _intakeDataSource.getExtraMealNames();

  /// See [IntakeDataSource.renameExtraMeals].
  Future<void> renameExtraMeals(
    Map<String, String> renames, {
    required Future<void> Function() andThen,
  }) => _intakeDataSource.renameExtraMeals(renames, andThen: andThen);

  /// See [IntakeDataSource.moveIntake].
  Future<bool> moveIntake(String intakeId, IntakeTypeEntity type) =>
      _intakeDataSource.moveIntake(
        intakeId,
        type.storedType,
        extraMeal: type.extraMeal,
      );

  Future<List<IntakeEntity>> getIntakeByDateAndType(
    IntakeTypeEntity intakeType,
    DateTime date, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    if (intakeType.isExtra) {
      final extraMealIntakes = await getExtraMealIntakesByDate(
        date,
        dayStartOffsetHours: dayStartOffsetHours,
        dayStartOffsetMinutes: dayStartOffsetMinutes,
      );
      return [
        for (final intake in extraMealIntakes)
          if (intake.type == intakeType) intake,
      ];
    }
    final intakeDBOList = await _intakeDataSource.getAllIntakesByDate(
      intakeType.storedType,
      date,
      dayStartOffsetHours: dayStartOffsetHours,
      dayStartOffsetMinutes: dayStartOffsetMinutes,
    );

    return intakeDBOList
        .map((intakeDBO) => IntakeEntity.fromIntakeDBO(intakeDBO))
        .toList();
  }

  Future<List<IntakeEntity>> getExtraMealIntakesByDate(
    DateTime date, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    final intakeDBOList = await _intakeDataSource.getExtraMealIntakesByDate(
      date,
      dayStartOffsetHours: dayStartOffsetHours,
      dayStartOffsetMinutes: dayStartOffsetMinutes,
    );
    return intakeDBOList.map(IntakeEntity.fromIntakeDBO).toList();
  }

  /// See [IntakeDataSource.getRecentlyAddedIntake].
  Future<List<IntakeEntity>> getRecentIntake({
    bool Function(String intakeId)? isHidden,
  }) async {
    final intakeList = await _intakeDataSource.getRecentlyAddedIntake(
      isHidden: isHidden,
    );

    return intakeList
        .map((intakeDBO) => IntakeEntity.fromIntakeDBO(intakeDBO))
        .toList();
  }

  /// What makes [meal] one row in the Recently list.
  static String recentKeyOf(MealEntity meal) =>
      IntakeDataSource.recentKeyFor(meal.code, meal.name);

  /// The id of every entry behind [meal]'s row in the Recently list.
  Future<List<String>> getIntakeIdsInRecentRow(MealEntity meal) {
    return _intakeDataSource.getIntakeIdsByRecentKey(recentKeyOf(meal));
  }

  /// See [IntakeDataSource.getHiddenRecentKeys].
  Set<String> getHiddenRecentKeys(bool Function(String intakeId) isHidden) =>
      _intakeDataSource.getHiddenRecentKeys(isHidden);

  Future<IntakeEntity?> getIntakeById(String intakeId) async {
    final result = await _intakeDataSource.getIntakeById(intakeId);
    return result == null ? null : IntakeEntity.fromIntakeDBO(result);
  }

  Future<List<IntakeEntity>> getCustomMealIntakes() async {
    final dboList = await _intakeDataSource.getCustomMealIntakes();
    return dboList.map(IntakeEntity.fromIntakeDBO).toList();
  }

  /// Rewrites every custom-meal intake whose key (code-or-name) matches
  /// [fromMealKey] to instead snapshot [toMeal]. Returns the rewritten
  /// before/after pairs so the caller can reconcile TrackedDay totals from
  /// the macro diff per intake.
  Future<List<(IntakeEntity, IntakeEntity)>> remapCustomMealOnIntakes({
    required String fromMealKey,
    required MealDBO toMeal,
  }) async {
    final rewrites = await _intakeDataSource.remapCustomMealOnIntakes(
      fromMealKey: fromMealKey,
      toMeal: toMeal,
    );
    return rewrites
        .map((pair) => (
              IntakeEntity.fromIntakeDBO(pair.$1),
              IntakeEntity.fromIntakeDBO(pair.$2),
            ))
        .toList();
  }

  /// Moves the entries logged with the custom meal known as [fromMealKey] to
  /// [toMeal]'s barcode and name, in every profile, after an edit changed
  /// them (#1417). See [IntakeDataSource.moveCustomMealInEveryProfile].
  Future<int> moveCustomMealInEveryProfile({
    required String fromMealKey,
    required MealDBO toMeal,
  }) => _intakeDataSource.moveCustomMealInEveryProfile(
    fromMealKey: fromMealKey,
    toMeal: toMeal,
  );

  /// The newest entry of [meal] in the active profile, matched by its
  /// source and [code]. See [IntakeDataSource.getLatestIntakeOfMeal].
  IntakeEntity? getLatestIntakeOfMeal(MealEntity meal, String code) {
    final dbo = _intakeDataSource.getLatestIntakeOfMeal(
      MealSourceDBO.fromMealSourceEntity(meal.source),
      code,
    );
    return dbo == null ? null : IntakeEntity.fromIntakeDBO(dbo);
  }

  /// Gives the active profile's entries logged with a custom meal the meal
  /// as it is now (#1467). See [IntakeDataSource.replaceCustomMealOnIntakes].
  Future<({int count, Future<void> Function() undo})>
  replaceCustomMealOnIntakes({
    required String mealKey,
    required MealDBO toMeal,
    required bool Function(IntakeDBO intake) where,
  }) => _intakeDataSource.replaceCustomMealOnIntakes(
    mealKey: mealKey,
    toMeal: toMeal,
    where: where,
  );
}
