import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/data/dbo/body_fat_log_dbo.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// The active profile's body fat readings, keyed by day (`yyyy-MM-dd`) so a
/// day holds at most one, like the weight log.
class BodyFatLogDataSource {
  final HiveDBProvider _db;

  BodyFatLogDataSource(this._db);

  Box<BodyFatLogDBO> get _box => _db.bodyFatLogBox;

  Future<void> addAllEntries(List<BodyFatLogDBO> entries) =>
      _box.putAll({for (final entry in entries) entry.day: entry});

  Future<List<BodyFatLogDBO>> allEntries() async => _box.values.toList();

  Future<void> deleteEntry(DateTime day) => _box.delete(day.toParsedDay());
}
