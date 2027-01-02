// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'hip_log_dbo.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class HipLogDBOAdapter extends TypeAdapter<HipLogDBO> {
  @override
  final typeId = 55;

  @override
  HipLogDBO read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return HipLogDBO(
      day: fields[0] as String,
      hipCm: (fields[1] as num).toDouble(),
    );
  }

  @override
  void write(BinaryWriter writer, HipLogDBO obj) {
    writer
      ..writeByte(2)
      ..writeByte(0)
      ..write(obj.day)
      ..writeByte(1)
      ..write(obj.hipCm);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HipLogDBOAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

HipLogDBO _$HipLogDBOFromJson(Map<String, dynamic> json) => HipLogDBO(
  day: json['day'] as String,
  hipCm: (json['hipCm'] as num).toDouble(),
);

Map<String, dynamic> _$HipLogDBOToJson(HipLogDBO instance) => <String, dynamic>{
  'day': instance.day,
  'hipCm': instance.hipCm,
};
