import 'package:opennutritracker/core/data/data_source/kept_barcode_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/kept_barcode_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/kept_barcode_entity.dart';

class KeptBarcodeRepository {
  final KeptBarcodeDataSource _dataSource;

  KeptBarcodeRepository(this._dataSource);

  /// Adds a row, also for a code that is already on the list: eating the
  /// same product twice is two entries, and an unwanted one can be removed.
  Future<void> keep({
    required String barcode,
    required DateTime day,
    required IntakeTypeEntity intakeType,
    double? amount,
    bool amountInOunces = false,
  }) => _dataSource.add(
    KeptBarcodeDBO(
      barcode: barcode,
      day: day,
      type: IntakeTypeDBO.fromIntakeTypeEntity(intakeType),
      amount: amount,
      amountInOunces: amount == null ? null : amountInOunces,
    ),
  );

  Future<void> remove(int id) => _dataSource.remove(id);

  /// Oldest first.
  List<KeptBarcodeEntity> getAll() => [
    for (final MapEntry(:key, :value) in _dataSource.getAll().entries)
      KeptBarcodeEntity.fromDBO(key, value),
  ];

  /// Fires after every change to the active profile's list. Ends when the
  /// profile is switched away.
  Stream<void> watch() => _dataSource.watch();
}
