import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/waist_log_dbo.dart';

/// The waist circumference recorded for one day (#1629).
class WaistLogEntity extends Equatable {
  /// Local midnight of the day.
  final DateTime day;

  final double waistCm;

  const WaistLogEntity({required this.day, required this.waistCm});

  factory WaistLogEntity.fromDBO(WaistLogDBO dbo) =>
      WaistLogEntity(day: DateTime.parse(dbo.day), waistCm: dbo.waistCm);

  @override
  List<Object?> get props => [day, waistCm];
}
