import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/utils/calc/logged_time.dart';

part 'weight_log_dbo.g.dart';

@HiveType(typeId: 2)
@JsonSerializable()
class WeightLogDBO extends HiveObject {
  @HiveField(0)
  @JsonKey(readValue: _loggedAtText, fromJson: LoggedTime.momentOfText)
  DateTime date;
  @HiveField(1)
  double weightKg;
  @HiveField(2)
  String? note;

  /// The UTC offset, in minutes, of the zone [date] was logged in (#1309);
  /// see [LoggedTime]. Null for readings stored before it was recorded. In
  /// JSON it follows the rule of `IntakeDBO`'s.
  ///
  /// Fields 3 and 4 are reserved for the weight import (#1296).
  @HiveField(5)
  @JsonKey(
    readValue: _loggedAtText,
    fromJson: LoggedTime.offsetOfText,
    includeToJson: false,
  )
  int? loggedUtcOffsetMinutes;

  WeightLogDBO({
    required this.date,
    required this.weightKg,
    this.note,
    this.loggedUtcOffsetMinutes,
  });

  /// The day this reading was logged for, as a local midnight wherever it is
  /// read, so it compares with the local days the charts window by. [date]
  /// as stored when no offset is recorded.
  DateTime get loggedDay {
    final clock = LoggedTime.wallClock(date, loggedUtcOffsetMinutes);
    return identical(clock, date)
        ? date
        : DateTime(clock.year, clock.month, clock.day);
  }

  factory WeightLogDBO.fromWeightLogEntity(WeightLogEntity entity) {
    return WeightLogDBO(
      date: entity.date,
      weightKg: entity.weightKg,
      note: entity.note,
      loggedUtcOffsetMinutes: LoggedTime.offsetOf(entity.date),
    );
  }

  static Object? _loggedAtText(Map<dynamic, dynamic> json, String _) =>
      LoggedTime.withOffset(
        json['date'] as String,
        json['loggedUtcOffsetMinutes'],
      );

  factory WeightLogDBO.fromJson(Map<String, dynamic> json) =>
      _$WeightLogDBOFromJson(json);

  Map<String, dynamic> toJson() => _$WeightLogDBOToJson(this)
    ..['date'] = LoggedTime.exportText(date, loggedUtcOffsetMinutes)
    ..['loggedUtcOffsetMinutes'] = LoggedTime.exportOffset(
      date,
      loggedUtcOffsetMinutes,
    );
}
