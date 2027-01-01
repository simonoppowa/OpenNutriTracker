import 'package:opennutritracker/core/data/data_source/day_log_data_source.dart';

/// A log with at most one entry a day: [E] in the app, [D] in the box and in
/// a backup.
abstract class DayLogRepository<E, D> {
  final DayLogDataSource<D> _dataSource;

  DayLogRepository(this._dataSource);

  E toEntity(D dbo);

  D toDBO(E entity);

  Future<void> addEntry(E entry) => _dataSource.addAllEntries([toDBO(entry)]);

  Future<void> addAllEntriesDBO(List<D> entries) =>
      _dataSource.addAllEntries(entries);

  Future<List<E>> getAllEntries() async =>
      (await _dataSource.allEntries()).map(toEntity).toList();

  Future<List<D>> getAllEntriesDBO() => _dataSource.allEntries();

  Future<void> deleteEntry(DateTime day) => _dataSource.deleteEntry(day);
}
