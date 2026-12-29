import 'package:opennutritracker/core/data/data_source/waist_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/waist_log_dbo.dart';
import 'package:opennutritracker/core/domain/entity/waist_log_entity.dart';

class WaistLogRepository {
  /// The log's file in a JSON backup, see `docs/export-format.md`.
  static const backupFileName = 'waist_log.json';

  final WaistLogDataSource _dataSource;

  WaistLogRepository(this._dataSource);

  Future<void> addEntry(WaistLogEntity entry) =>
      _dataSource.addAllEntries([WaistLogDBO.fromEntity(entry)]);

  Future<void> addAllEntriesDBO(List<WaistLogDBO> entries) =>
      _dataSource.addAllEntries(entries);

  Future<List<WaistLogEntity>> getAllEntries() async =>
      (await _dataSource.allEntries()).map(WaistLogEntity.fromDBO).toList();

  Future<List<WaistLogDBO>> getAllEntriesDBO() => _dataSource.allEntries();

  Future<void> deleteEntry(DateTime day) => _dataSource.deleteEntry(day);
}
