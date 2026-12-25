// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'prepared_food_dbo.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class PreparedFoodDBOAdapter extends TypeAdapter<PreparedFoodDBO> {
  @override
  final typeId = 36;

  @override
  PreparedFoodDBO read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return PreparedFoodDBO(
      id: fields[0] as String,
      meal: fields[1] as MealDBO,
      portions: (fields[2] as num).toDouble(),
      portionSize: (fields[3] as num).toDouble(),
      preparedAt: fields[4] as DateTime,
      intakeIds: fields[5] == null
          ? const []
          : (fields[5] as List).cast<String>(),
      portionsWithoutEntry: fields[6] == null
          ? 0
          : (fields[6] as num).toDouble(),
    );
  }

  @override
  void write(BinaryWriter writer, PreparedFoodDBO obj) {
    writer
      ..writeByte(7)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.meal)
      ..writeByte(2)
      ..write(obj.portions)
      ..writeByte(3)
      ..write(obj.portionSize)
      ..writeByte(4)
      ..write(obj.preparedAt)
      ..writeByte(5)
      ..write(obj.intakeIds)
      ..writeByte(6)
      ..write(obj.portionsWithoutEntry);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PreparedFoodDBOAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
