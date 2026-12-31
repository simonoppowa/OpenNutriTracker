// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'waist_log_dbo.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class WaistLogDBOAdapter extends TypeAdapter<WaistLogDBO> {
  @override
  final typeId = 40;

  @override
  WaistLogDBO read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return WaistLogDBO(
      day: fields[0] as String,
      waistCm: (fields[1] as num).toDouble(),
    );
  }

  @override
  void write(BinaryWriter writer, WaistLogDBO obj) {
    writer
      ..writeByte(2)
      ..writeByte(0)
      ..write(obj.day)
      ..writeByte(1)
      ..write(obj.waistCm);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WaistLogDBOAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

WaistLogDBO _$WaistLogDBOFromJson(Map<String, dynamic> json) => WaistLogDBO(
  day: json['day'] as String,
  waistCm: (json['waistCm'] as num).toDouble(),
);

Map<String, dynamic> _$WaistLogDBOToJson(WaistLogDBO instance) =>
    <String, dynamic>{'day': instance.day, 'waistCm': instance.waistCm};
