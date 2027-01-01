import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/body_fat_log_dbo.dart';

/// The body fat percentage recorded for one day (#1287).
class BodyFatLogEntity extends Equatable {
  /// Local midnight of the day.
  final DateTime day;

  /// 0..100, so 22.5 means 22.5 %.
  final double percent;

  const BodyFatLogEntity({required this.day, required this.percent});

  factory BodyFatLogEntity.fromDBO(BodyFatLogDBO dbo) =>
      BodyFatLogEntity(day: DateTime.parse(dbo.day), percent: dbo.percent);

  @override
  List<Object?> get props => [day, percent];
}
