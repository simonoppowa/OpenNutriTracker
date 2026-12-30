import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/data/dbo/kept_barcode_dbo.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// The active profile's "look up later" box (#1692), keyed by Hive's own
/// increasing integer, so the rows come back in the order they were kept.
class KeptBarcodeDataSource {
  final HiveDBProvider _db;

  KeptBarcodeDataSource(this._db);

  Box<KeptBarcodeDBO> get _box => _db.keptBarcodeBox;

  Future<void> add(KeptBarcodeDBO barcode) => _box.add(barcode);

  Future<void> remove(int key) => _box.delete(key);

  Map<int, KeptBarcodeDBO> getAll() => _box.toMap().cast<int, KeptBarcodeDBO>();

  Stream<void> watch() => _box.watch().map((_) {});
}
