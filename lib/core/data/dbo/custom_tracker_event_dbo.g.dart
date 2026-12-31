// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'custom_tracker_event_dbo.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class CustomTrackerEventDBOAdapter extends TypeAdapter<CustomTrackerEventDBO> {
  @override
  final typeId = 42;

  @override
  CustomTrackerEventDBO read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return CustomTrackerEventDBO(
      id: fields[0] as String,
      trackerId: fields[1] as String,
      dateTime: fields[2] as DateTime,
      loggedUtcOffsetMinutes: (fields[3] as num?)?.toInt(),
    );
  }

  @override
  void write(BinaryWriter writer, CustomTrackerEventDBO obj) {
    writer
      ..writeByte(4)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.trackerId)
      ..writeByte(2)
      ..write(obj.dateTime)
      ..writeByte(3)
      ..write(obj.loggedUtcOffsetMinutes);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CustomTrackerEventDBOAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

CustomTrackerEventDBO _$CustomTrackerEventDBOFromJson(
  Map<String, dynamic> json,
) => CustomTrackerEventDBO(
  id: json['id'] as String,
  trackerId: json['trackerId'] as String,
  dateTime: LoggedTime.momentOfText(
    CustomTrackerEventDBO._loggedAtText(json, 'dateTime') as String,
  ),
  loggedUtcOffsetMinutes: LoggedTime.offsetOfText(
    CustomTrackerEventDBO._loggedAtText(json, 'loggedUtcOffsetMinutes')
        as String,
  ),
);

Map<String, dynamic> _$CustomTrackerEventDBOToJson(
  CustomTrackerEventDBO instance,
) => <String, dynamic>{
  'id': instance.id,
  'trackerId': instance.trackerId,
  'dateTime': instance.dateTime.toIso8601String(),
};
