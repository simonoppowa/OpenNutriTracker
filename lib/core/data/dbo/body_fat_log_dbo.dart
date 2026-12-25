import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

part 'body_fat_log_dbo.g.dart';

/// One body fat reading (#1287). Type ID 37: open changes claim 35 and 36.
@HiveType(typeId: 37)
@JsonSerializable()
class BodyFatLogDBO extends HiveObject {
  /// The calendar day as `yyyy-MM-dd`, which is also the box key. Text, not
  /// a `DateTime`: a stored instant shows a neighbouring day after a
  /// time-zone change, as the weight log had to work around (#1418).
  @HiveField(0)
  final String day;
  @HiveField(1)
  final double percent;

  BodyFatLogDBO({required this.day, required this.percent});

  factory BodyFatLogDBO.fromEntity(BodyFatLogEntity entity) =>
      BodyFatLogDBO(day: entity.day.toParsedDay(), percent: entity.percent);

  /// Reads one backup row. A day that does not exist or a percentage the app
  /// would not accept by hand is a [FormatException], so the import rejects
  /// the file instead of storing a row the history cannot show.
  factory BodyFatLogDBO.fromJson(Map<String, dynamic> json) {
    final dbo = _$BodyFatLogDBOFromJson(json);
    // `DateTime.parse` rolls 2026-02-31 over to March, hence the comparison.
    if (DateTime.tryParse(dbo.day)?.toParsedDay() != dbo.day) {
      throw FormatException('Not a yyyy-MM-dd day', dbo.day);
    }
    if (!Ranges.isValidBodyFatPercent(dbo.percent)) {
      throw FormatException('Not a body fat percentage', dbo.percent);
    }
    return dbo;
  }

  Map<String, dynamic> toJson() => _$BodyFatLogDBOToJson(this);
}
