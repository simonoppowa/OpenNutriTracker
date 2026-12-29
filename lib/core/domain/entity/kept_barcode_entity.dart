import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/kept_barcode_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';

/// An amount typed before the food was known: in oz / fl oz, or in g / ml.
typedef TypedAmount = ({double value, bool inOunces});

/// A barcode on the "look up later" list (#1692).
class KeptBarcodeEntity extends Equatable {
  /// The row's key in the active profile's box. The same code can be on the
  /// list more than once, so the code does not identify a row.
  final int id;
  final String barcode;
  final DateTime day;
  final IntakeTypeEntity intakeType;

  /// In g / ml, or in oz / fl oz when [amountInOunces].
  final double? amount;
  final bool amountInOunces;

  const KeptBarcodeEntity({
    required this.id,
    required this.barcode,
    required this.day,
    required this.intakeType,
    this.amount,
    this.amountInOunces = false,
  });

  factory KeptBarcodeEntity.fromDBO(int id, KeptBarcodeDBO dbo) =>
      KeptBarcodeEntity(
        id: id,
        barcode: dbo.barcode,
        day: dbo.day,
        intakeType: IntakeTypeEntity.fromStored(
          dbo.type,
          extraMeal: dbo.extraMeal,
        ),
        amount: dbo.amount,
        amountInOunces: dbo.amountInOunces ?? false,
      );

  TypedAmount? get typedAmount => switch (amount) {
    final value? => (value: value, inOunces: amountInOunces),
    null => null,
  };

  @override
  List<Object?> get props => [
    id,
    barcode,
    day,
    intakeType,
    amount,
    amountInOunces,
  ];
}
