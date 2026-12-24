import 'package:hive_ce/hive.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';

part 'intake_dbo.g.dart';

@HiveType(typeId: 0)
@JsonSerializable()
class IntakeDBO extends HiveObject {
  @HiveField(0)
  String id;
  @HiveField(1)
  String unit;
  @HiveField(2)
  double amount;
  @HiveField(3)
  IntakeTypeDBO type;

  @HiveField(4)
  MealDBO meal;

  @HiveField(5)
  DateTime dateTime;

  // #1562: the name of the extra meal the entry is in, or null for one of the
  // four meals in [type]. An entry in an extra meal is stored with the type
  // snack, so a build without this field, which skips it, lists the entry
  // under Snack. Left out of the JSON when null, so a backup without extra
  // meals is the same as before. Field 6 is in use by open PR #1625.
  @HiveField(7)
  @JsonKey(includeIfNull: false)
  String? extraMeal;

  IntakeDBO({
    required this.id,
    required this.unit,
    required this.amount,
    required this.type,
    required this.meal,
    required this.dateTime,
    this.extraMeal,
  });

  factory IntakeDBO.fromIntakeEntity(IntakeEntity entity) {
    return IntakeDBO(
      id: entity.id,
      unit: entity.unit,
      amount: entity.amount,
      type: entity.type.storedType,
      meal: MealDBO.fromMealEntity(entity.meal),
      dateTime: entity.dateTime,
      extraMeal: entity.type.extraMeal,
    );
  }

  factory IntakeDBO.fromJson(Map<String, dynamic> json) =>
      _$IntakeDBOFromJson(json);

  Map<String, dynamic> toJson() => _$IntakeDBOToJson(this);
}
