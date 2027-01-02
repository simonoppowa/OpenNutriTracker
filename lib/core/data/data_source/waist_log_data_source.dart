import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/data/data_source/day_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/waist_log_dbo.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// The active profile's waist measurements, at most one a day.
class WaistLogDataSource extends DayLogDataSource<WaistLogDBO> {
  final HiveDBProvider _db;

  WaistLogDataSource(this._db);

  @override
  Box<WaistLogDBO> get box => _db.waistLogBox;

  @override
  String dayOf(WaistLogDBO entry) => entry.day;
}
