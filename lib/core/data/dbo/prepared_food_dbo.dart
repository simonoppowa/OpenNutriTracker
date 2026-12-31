import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';

part 'prepared_food_dbo.g.dart';

/// Food cooked ahead and eaten in portions over several days (#745).
///
/// It stores no "portions left". Each portion eaten is an ordinary diary
/// entry, and [intakeIds] names those entries; what is left follows from
/// them (`PreparedFoodRepository`). So there is no second number that a crash
/// between two writes, or a later edit of the entry, could leave wrong.
///
/// Not part of the export, so it has no JSON form.
@HiveType(typeId: 36)
class PreparedFoodDBO extends HiveObject {
  @HiveField(0)
  final String id;

  /// The food as it was cooked. A copy, so editing or deleting the recipe or
  /// saved meal later does not change it.
  @HiveField(1)
  final MealDBO meal;

  @HiveField(2)
  final double portions;

  /// One portion in the meal's base unit, gram or millilitre.
  @HiveField(3)
  final double portionSize;

  @HiveField(4)
  final DateTime preparedAt;

  /// The diary entries logged from this food. An id is added before its entry
  /// is stored, so one that names no entry stands for nothing eaten.
  @HiveField(5)
  final List<String> intakeIds;

  /// Portions eaten whose diary entries were removed along with a deleted
  /// custom meal, so the food is gone although no entry shows it.
  @HiveField(6)
  final double portionsWithoutEntry;

  PreparedFoodDBO({
    required this.id,
    required this.meal,
    required this.portions,
    required this.portionSize,
    required this.preparedAt,
    this.intakeIds = const [],
    this.portionsWithoutEntry = 0,
  });

  PreparedFoodDBO copyWith({
    List<String>? intakeIds,
    double? portionsWithoutEntry,
  }) => PreparedFoodDBO(
    id: id,
    meal: meal,
    portions: portions,
    portionSize: portionSize,
    preparedAt: preparedAt,
    intakeIds: intakeIds ?? this.intakeIds,
    portionsWithoutEntry: portionsWithoutEntry ?? this.portionsWithoutEntry,
  );
}
