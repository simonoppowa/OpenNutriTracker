// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'kept_barcode_dbo.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class KeptBarcodeDBOAdapter extends TypeAdapter<KeptBarcodeDBO> {
  @override
  final typeId = 37;

  @override
  KeptBarcodeDBO read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return KeptBarcodeDBO(
      barcode: fields[0] as String,
      day: fields[1] as DateTime,
      type: fields[2] as IntakeTypeDBO,
      amount: (fields[3] as num?)?.toDouble(),
      amountInOunces: fields[4] as bool?,
      extraMeal: fields[5] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, KeptBarcodeDBO obj) {
    writer
      ..writeByte(6)
      ..writeByte(0)
      ..write(obj.barcode)
      ..writeByte(1)
      ..write(obj.day)
      ..writeByte(2)
      ..write(obj.type)
      ..writeByte(3)
      ..write(obj.amount)
      ..writeByte(4)
      ..write(obj.amountInOunces)
      ..writeByte(5)
      ..write(obj.extraMeal);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KeptBarcodeDBOAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
