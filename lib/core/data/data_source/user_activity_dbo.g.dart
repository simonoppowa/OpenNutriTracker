// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'user_activity_dbo.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class UserActivityDBOAdapter extends TypeAdapter<UserActivityDBO> {
  @override
  final typeId = 10;

  @override
  UserActivityDBO read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return UserActivityDBO(
      fields[0] as String,
      (fields[1] as num).toDouble(),
      (fields[2] as num).toDouble(),
      fields[3] as DateTime,
      fields[4] as PhysicalActivityDBO,
      userKcal: (fields[5] as num?)?.toDouble(),
      externalId: fields[6] as String?,
      sourceReportedKcal: (fields[7] as num?)?.toDouble(),
      loggedUtcOffsetMinutes: (fields[8] as num?)?.toInt(),
    );
  }

  @override
  void write(BinaryWriter writer, UserActivityDBO obj) {
    writer
      ..writeByte(9)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.duration)
      ..writeByte(2)
      ..write(obj.burnedKcal)
      ..writeByte(3)
      ..write(obj.date)
      ..writeByte(4)
      ..write(obj.physicalActivityDBO)
      ..writeByte(5)
      ..write(obj.userKcal)
      ..writeByte(6)
      ..write(obj.externalId)
      ..writeByte(7)
      ..write(obj.sourceReportedKcal)
      ..writeByte(8)
      ..write(obj.loggedUtcOffsetMinutes);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserActivityDBOAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

UserActivityDBO _$UserActivityDBOFromJson(Map<String, dynamic> json) =>
    UserActivityDBO(
      json['id'] as String,
      (json['duration'] as num).toDouble(),
      (json['burnedKcal'] as num).toDouble(),
      LoggedTime.momentOfText(
        UserActivityDBO._loggedAtText(json, 'date') as String,
      ),
      PhysicalActivityDBO.fromJson(
        json['physicalActivityDBO'] as Map<String, dynamic>,
      ),
      userKcal: (json['userKcal'] as num?)?.toDouble(),
      externalId: json['externalId'] as String?,
      sourceReportedKcal: (json['sourceReportedKcal'] as num?)?.toDouble(),
      loggedUtcOffsetMinutes: LoggedTime.offsetOfText(
        UserActivityDBO._loggedAtText(json, 'loggedUtcOffsetMinutes') as String,
      ),
    );

Map<String, dynamic> _$UserActivityDBOToJson(UserActivityDBO instance) =>
    <String, dynamic>{
      'id': instance.id,
      'duration': instance.duration,
      'burnedKcal': instance.burnedKcal,
      'date': instance.date.toIso8601String(),
      'physicalActivityDBO': instance.physicalActivityDBO,
      'userKcal': instance.userKcal,
      'externalId': instance.externalId,
      'sourceReportedKcal': instance.sourceReportedKcal,
    };
