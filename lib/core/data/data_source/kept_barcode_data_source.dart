import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/data/data_source/box_put_back.dart';
import 'package:opennutritracker/core/data/dbo/kept_barcode_dbo.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// The active profile's "look up later" box (#1692), keyed by Hive's own
/// increasing integer, so the rows come back in the order they were kept.
class KeptBarcodeDataSource {
  final HiveDBProvider _db;

  KeptBarcodeDataSource(this._db);

  Box<KeptBarcodeDBO> get _box => _db.keptBarcodeBox;

  Future<void> add(KeptBarcodeDBO barcode) => _box.add(barcode);

  Future<void> remove(int key) => _box.delete(key);

  /// Moves the rows of each extra meal in [renames] (old key to new name) to
  /// the new name, then runs [andThen]. When either fails they move back.
  Future<void> renameExtraMeals(
    Map<String, String> renames, {
    required Future<void> Function() andThen,
  }) {
    String? newNameOf(KeptBarcodeDBO row) =>
        renames[ExtraMealName.keyOf(row.extraMeal ?? '')];
    return _box.putBackOnFailure(() async {
      await _box.putAll({
        for (final MapEntry(:key, :value) in _box.toMap().entries)
          if (newNameOf(value) case final name?)
            key: KeptBarcodeDBO(
              barcode: value.barcode,
              day: value.day,
              type: value.type,
              amount: value.amount,
              amountInOunces: value.amountInOunces,
              extraMeal: name,
            ),
      });
      await andThen();
    }, where: (row) => newNameOf(row) != null);
  }

  Map<int, KeptBarcodeDBO> getAll() => _box.toMap().cast<int, KeptBarcodeDBO>();

  Stream<void> watch() => _box.watch().map((_) {});
}
