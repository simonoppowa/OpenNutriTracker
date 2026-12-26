// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'body_fat_log_dbo.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class BodyFatLogDBOAdapter extends TypeAdapter<BodyFatLogDBO> {
  @override
  final typeId = 38;

  @override
  BodyFatLogDBO read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return BodyFatLogDBO(
      day: fields[0] as String,
      percent: (fields[1] as num).toDouble(),
    );
  }

  @override
  void write(BinaryWriter writer, BodyFatLogDBO obj) {
    writer
      ..writeByte(2)
      ..writeByte(0)
      ..write(obj.day)
      ..writeByte(1)
      ..write(obj.percent);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BodyFatLogDBOAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

BodyFatLogDBO _$BodyFatLogDBOFromJson(Map<String, dynamic> json) =>
    BodyFatLogDBO(
      day: json['day'] as String,
      percent: (json['percent'] as num).toDouble(),
    );

Map<String, dynamic> _$BodyFatLogDBOToJson(BodyFatLogDBO instance) =>
    <String, dynamic>{'day': instance.day, 'percent': instance.percent};
