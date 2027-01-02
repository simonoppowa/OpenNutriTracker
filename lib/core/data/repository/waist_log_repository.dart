import 'package:opennutritracker/core/data/data_source/waist_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/waist_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/day_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/waist_log_entity.dart';

class WaistLogRepository extends DayLogRepository<WaistLogEntity, WaistLogDBO> {
  /// The log's file in a JSON backup, see `docs/export-format.md`.
  static const backupFileName = 'waist_log.json';

  WaistLogRepository(WaistLogDataSource super.dataSource);

  @override
  WaistLogEntity toEntity(WaistLogDBO dbo) => WaistLogEntity.fromDBO(dbo);

  @override
  WaistLogDBO toDBO(WaistLogEntity entity) => WaistLogDBO.fromEntity(entity);
}
