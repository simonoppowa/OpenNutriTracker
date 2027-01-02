import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';

class WaterIntakeEntity extends Equatable {
  final String id;
  final DateTime dateTime;
  final int amountMl;

  /// The zone [dateTime] was logged in, for an entry that is stored later
  /// than it was logged. Null for the zone the device is in now.
  final int? loggedUtcOffsetMinutes;

  const WaterIntakeEntity({
    required this.id,
    required this.dateTime,
    required this.amountMl,
    this.loggedUtcOffsetMinutes,
  });

  factory WaterIntakeEntity.fromWaterIntakeDBO(WaterIntakeDBO dbo) {
    return WaterIntakeEntity(
      id: dbo.id,
      dateTime: dbo.loggedDateTime,
      amountMl: dbo.amountMl,
    );
  }

  @override
  List<Object?> get props => [id, dateTime, amountMl, loggedUtcOffsetMinutes];
}
