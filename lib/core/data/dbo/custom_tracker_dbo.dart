import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';

part 'custom_tracker_dbo.g.dart';

/// Something the user counts under a name of their own (#1304). Type IDs 41
/// and 42 because open changes claim the ones between 23 and them.
@HiveType(typeId: 41)
@JsonSerializable()
class CustomTrackerDBO extends HiveObject {
  @HiveField(0)
  final String id;
  @HiveField(1)
  final String name;

  /// A [CustomTrackerIcon] by name. Kept as text so an icon a later build adds
  /// still reads, as the default one, here.
  @HiveField(2)
  final String icon;

  /// Orders the list; nothing else reads it.
  @HiveField(3)
  @JsonKey(toJson: _utcText)
  final DateTime createdAt;

  CustomTrackerDBO({
    required this.id,
    required this.name,
    required this.icon,
    required this.createdAt,
  });

  factory CustomTrackerDBO.fromEntity(CustomTrackerEntity entity) =>
      CustomTrackerDBO(
        id: entity.id,
        name: entity.name,
        icon: entity.icon.name,
        createdAt: entity.createdAt,
      );

  /// Reads one backup row. A blank id or name is a [FormatException], so the
  /// import rejects the file instead of storing a tracker nobody can tell
  /// apart from the others.
  factory CustomTrackerDBO.fromJson(Map<String, dynamic> json) {
    final dbo = _$CustomTrackerDBOFromJson(json);
    if (dbo.id.trim().isEmpty) {
      throw const FormatException('A tracker needs an id');
    }
    if (dbo.name.trim().isEmpty) {
      throw const FormatException('A tracker needs a name');
    }
    return dbo;
  }

  Map<String, dynamic> toJson() => _$CustomTrackerDBOToJson(this);

  static String _utcText(DateTime moment) => moment.toUtc().toIso8601String();
}
