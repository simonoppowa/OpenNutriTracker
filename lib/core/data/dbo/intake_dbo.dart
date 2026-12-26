import 'package:hive_ce/hive.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/utils/calc/logged_time.dart';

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
  @JsonKey(readValue: _loggedAtText, fromJson: LoggedTime.momentOfText)
  DateTime dateTime;

  /// The UTC offset, in minutes, of the zone [dateTime] was logged in
  /// (#1309); see [LoggedTime]. Null for entries stored before it was
  /// recorded, and for a UTC day label.
  ///
  /// [toJson] writes it beside [dateTime], which it writes as that zone's
  /// clock; a file without it is read in the zone it is restored in.
  @HiveField(6)
  @JsonKey(
    readValue: _loggedAtText,
    fromJson: LoggedTime.offsetOfText,
    includeToJson: false,
  )
  int? loggedUtcOffsetMinutes;

  // #1562: the name of the extra meal the entry is in, or null for one of the
  // four meals in [type]. An entry in an extra meal is stored with the type
  // snack, so a build without this field, which skips it, lists the entry
  // under Snack. Left out of the JSON when null, so a backup without extra
  // meals is the same as before.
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
    this.loggedUtcOffsetMinutes,
    this.extraMeal,
  });

  /// [dateTime] on the clock of the zone it was logged in, as a local
  /// time: the day the Diary lists this entry on, wherever it is read.
  DateTime get loggedDateTime =>
      LoggedTime.localWallClock(dateTime, loggedUtcOffsetMinutes);

  /// The same clock for day keys, without a lookup of the current zone.
  DateTime get loggedWallClock =>
      LoggedTime.wallClock(dateTime, loggedUtcOffsetMinutes);

  factory IntakeDBO.fromIntakeEntity(IntakeEntity entity) {
    return IntakeDBO(
      id: entity.id,
      unit: entity.unit,
      amount: entity.amount,
      type: entity.type.storedType,
      meal: MealDBO.fromMealEntity(entity.meal),
      dateTime: entity.dateTime,
      loggedUtcOffsetMinutes: LoggedTime.offsetOf(entity.dateTime),
      extraMeal: entity.type.extraMeal,
    );
  }

  static Object? _loggedAtText(Map<dynamic, dynamic> json, String _) =>
      LoggedTime.withOffset(
        json['dateTime'] as String,
        json['loggedUtcOffsetMinutes'],
      );

  factory IntakeDBO.fromJson(Map<String, dynamic> json) =>
      _$IntakeDBOFromJson(json);

  Map<String, dynamic> toJson() => _$IntakeDBOToJson(this)
    ..['dateTime'] = LoggedTime.exportText(dateTime, loggedUtcOffsetMinutes)
    ..['loggedUtcOffsetMinutes'] = LoggedTime.exportOffset(
      dateTime,
      loggedUtcOffsetMinutes,
    );
}
