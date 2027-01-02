import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:opennutritracker/core/domain/entity/hip_log_entity.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

part 'hip_log_dbo.g.dart';

/// One hip measurement (#1629), stored like `WaistLogDBO`. Type ID 55: open
/// changes claim lower free ones.
@HiveType(typeId: 55)
@JsonSerializable()
class HipLogDBO extends HiveObject {
  /// The calendar day as `yyyy-MM-dd`, which is also the box key.
  @HiveField(0)
  final String day;

  /// Always centimetres, whatever unit it was typed in.
  @HiveField(1)
  final double hipCm;

  HipLogDBO({required this.day, required this.hipCm});

  factory HipLogDBO.fromEntity(HipLogEntity entity) =>
      HipLogDBO(day: entity.day.toParsedDay(), hipCm: entity.hipCm);

  /// Reads one backup row. A day that does not exist or a measurement the
  /// app would not accept by hand is a [FormatException], so the import
  /// rejects the file instead of storing a row the history cannot show.
  factory HipLogDBO.fromJson(Map<String, dynamic> json) {
    final dbo = _$HipLogDBOFromJson(json);
    dbo.day.requireCalendarDay();
    if (!Ranges.isValidHipCm(dbo.hipCm)) {
      throw FormatException('Not a hip circumference in cm', dbo.hipCm);
    }
    return dbo;
  }

  Map<String, dynamic> toJson() => _$HipLogDBOToJson(this);
}
