import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/data/dbo/waist_log_dbo.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// The active profile's waist measurements, keyed by day (`yyyy-MM-dd`) so a
/// day holds at most one, like the weight log.
class WaistLogDataSource {
  final HiveDBProvider _db;

  WaistLogDataSource(this._db);

  Box<WaistLogDBO> get _box => _db.waistLogBox;

  Future<void> addAllEntries(List<WaistLogDBO> entries) =>
      _box.putAll({for (final entry in entries) entry.day: entry});

  Future<List<WaistLogDBO>> allEntries() async => _box.values.toList();

  Future<void> deleteEntry(DateTime day) => _box.delete(day.toParsedDay());
}
