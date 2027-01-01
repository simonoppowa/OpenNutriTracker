import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/data/data_source/day_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/hip_log_dbo.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// The active profile's hip measurements, at most one a day.
class HipLogDataSource extends DayLogDataSource<HipLogDBO> {
  final HiveDBProvider _db;

  HipLogDataSource(this._db);

  @override
  Box<HipLogDBO> get box => _db.hipLogBox;

  @override
  String dayOf(HipLogDBO entry) => entry.day;
}
