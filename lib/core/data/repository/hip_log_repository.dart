import 'package:opennutritracker/core/data/data_source/hip_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/hip_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/day_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/hip_log_entity.dart';

class HipLogRepository extends DayLogRepository<HipLogEntity, HipLogDBO> {
  /// The log's file in a JSON backup, see `docs/export-format.md`.
  static const backupFileName = 'hip_log.json';

  HipLogRepository(HipLogDataSource super.dataSource);

  @override
  HipLogEntity toEntity(HipLogDBO dbo) => HipLogEntity.fromDBO(dbo);

  @override
  HipLogDBO toDBO(HipLogEntity entity) => HipLogDBO.fromEntity(entity);
}
