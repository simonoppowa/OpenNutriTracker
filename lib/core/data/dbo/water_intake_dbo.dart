import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/utils/calc/logged_time.dart';

part 'water_intake_dbo.g.dart';

@HiveType(typeId: 19)
@JsonSerializable()
class WaterIntakeDBO extends HiveObject {
  @HiveField(0)
  String id;
  @HiveField(1)
  @JsonKey(readValue: _loggedAtText, fromJson: LoggedTime.momentOfText)
  DateTime dateTime;
  @HiveField(2)
  int amountMl;

  /// The UTC offset, in minutes, of the zone [dateTime] was logged in
  /// (#1309); see [LoggedTime]. Null for entries stored before it was
  /// recorded. In JSON it follows the rule of `IntakeDBO`'s.
  @HiveField(3)
  @JsonKey(
    readValue: _loggedAtText,
    fromJson: LoggedTime.offsetOfText,
    includeToJson: false,
  )
  int? loggedUtcOffsetMinutes;

  WaterIntakeDBO({
    required this.id,
    required this.dateTime,
    required this.amountMl,
    this.loggedUtcOffsetMinutes,
  });

  /// [dateTime] on the clock of the zone it was logged in, as a local
  /// time: the day this entry counts towards, wherever it is read.
  DateTime get loggedDateTime =>
      LoggedTime.localWallClock(dateTime, loggedUtcOffsetMinutes);

  factory WaterIntakeDBO.fromWaterIntakeEntity(WaterIntakeEntity entity) {
    return WaterIntakeDBO(
      id: entity.id,
      dateTime: entity.dateTime,
      amountMl: entity.amountMl,
      loggedUtcOffsetMinutes:
          entity.loggedUtcOffsetMinutes ?? LoggedTime.offsetOf(entity.dateTime),
    );
  }

  static Object? _loggedAtText(Map<dynamic, dynamic> json, String _) =>
      LoggedTime.withOffset(
        json['dateTime'] as String,
        json['loggedUtcOffsetMinutes'],
      );

  factory WaterIntakeDBO.fromJson(Map<String, dynamic> json) =>
      _$WaterIntakeDBOFromJson(json);

  Map<String, dynamic> toJson() => _$WaterIntakeDBOToJson(this)
    ..['dateTime'] = LoggedTime.exportText(dateTime, loggedUtcOffsetMinutes)
    ..['loggedUtcOffsetMinutes'] = LoggedTime.exportOffset(
      dateTime,
      loggedUtcOffsetMinutes,
    );
}
