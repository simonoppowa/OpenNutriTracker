import 'package:opennutritracker/core/data/data_source/body_fat_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/body_fat_log_dbo.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';

class BodyFatLogRepository {
  /// The log's file in a JSON backup, see `docs/export-format.md`.
  static const backupFileName = 'body_fat_log.json';

  final BodyFatLogDataSource _dataSource;

  BodyFatLogRepository(this._dataSource);

  Future<void> addEntry(BodyFatLogEntity entry) =>
      _dataSource.addAllEntries([BodyFatLogDBO.fromEntity(entry)]);

  Future<void> addAllEntriesDBO(List<BodyFatLogDBO> entries) =>
      _dataSource.addAllEntries(entries);

  Future<List<BodyFatLogEntity>> getAllEntries() async =>
      (await _dataSource.allEntries()).map(BodyFatLogEntity.fromDBO).toList();

  Future<List<BodyFatLogDBO>> getAllEntriesDBO() => _dataSource.allEntries();

  Future<void> deleteEntry(DateTime day) => _dataSource.deleteEntry(day);
}
