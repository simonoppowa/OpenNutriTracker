import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/hip_log_dbo.dart';

/// The hip circumference recorded for one day (#1629).
class HipLogEntity extends Equatable {
  /// Local midnight of the day.
  final DateTime day;

  final double hipCm;

  const HipLogEntity({required this.day, required this.hipCm});

  factory HipLogEntity.fromDBO(HipLogDBO dbo) =>
      HipLogEntity(day: DateTime.parse(dbo.day), hipCm: dbo.hipCm);

  @override
  List<Object?> get props => [day, hipCm];
}
