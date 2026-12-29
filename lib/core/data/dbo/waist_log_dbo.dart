import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:opennutritracker/core/domain/entity/waist_log_entity.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

part 'waist_log_dbo.g.dart';

/// One waist measurement (#1629). Type ID 40: open changes claim 35 to 39.
@HiveType(typeId: 40)
@JsonSerializable()
class WaistLogDBO extends HiveObject {
  /// The calendar day as `yyyy-MM-dd`, which is also the box key. Text, not
  /// a `DateTime`: a stored instant shows a neighbouring day after a
  /// time-zone change, as the weight log had to work around (#1418).
  @HiveField(0)
  final String day;

  /// Always centimetres, whatever unit it was typed in.
  @HiveField(1)
  final double waistCm;

  WaistLogDBO({required this.day, required this.waistCm});

  factory WaistLogDBO.fromEntity(WaistLogEntity entity) =>
      WaistLogDBO(day: entity.day.toParsedDay(), waistCm: entity.waistCm);

  /// Reads one backup row. A day that does not exist or a measurement the
  /// app would not accept by hand is a [FormatException], so the import
  /// rejects the file instead of storing a row the history cannot show.
  factory WaistLogDBO.fromJson(Map<String, dynamic> json) {
    final dbo = _$WaistLogDBOFromJson(json);
    // `DateTime.parse` rolls 2026-02-31 over to March, hence the comparison.
    if (DateTime.tryParse(dbo.day)?.toParsedDay() != dbo.day) {
      throw FormatException('Not a yyyy-MM-dd day', dbo.day);
    }
    if (!Ranges.isValidWaistCm(dbo.waistCm)) {
      throw FormatException('Not a waist circumference in cm', dbo.waistCm);
    }
    return dbo;
  }

  Map<String, dynamic> toJson() => _$WaistLogDBOToJson(this);
}
