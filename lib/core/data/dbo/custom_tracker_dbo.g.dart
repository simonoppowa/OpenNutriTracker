// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'custom_tracker_dbo.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class CustomTrackerDBOAdapter extends TypeAdapter<CustomTrackerDBO> {
  @override
  final typeId = 41;

  @override
  CustomTrackerDBO read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return CustomTrackerDBO(
      id: fields[0] as String,
      name: fields[1] as String,
      icon: fields[2] as String,
      createdAt: fields[3] as DateTime,
    );
  }

  @override
  void write(BinaryWriter writer, CustomTrackerDBO obj) {
    writer
      ..writeByte(4)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.icon)
      ..writeByte(3)
      ..write(obj.createdAt);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CustomTrackerDBOAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

CustomTrackerDBO _$CustomTrackerDBOFromJson(Map<String, dynamic> json) =>
    CustomTrackerDBO(
      id: json['id'] as String,
      name: json['name'] as String,
      icon: json['icon'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );

Map<String, dynamic> _$CustomTrackerDBOToJson(CustomTrackerDBO instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'icon': instance.icon,
      'createdAt': CustomTrackerDBO._utcText(instance.createdAt),
    };
