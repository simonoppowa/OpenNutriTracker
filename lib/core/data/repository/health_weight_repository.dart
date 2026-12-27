import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/domain/entity/health_weight_record.dart';

/// The active profile's settings and bookkeeping for writing its weights to
/// the platform health store: the opt-in, and one [HealthWeightRecord] per
/// day it has written or still has to write.
///
/// Nothing here awaits before it reads or starts to write, so a caller that
/// checked which profile is active gets that profile's data.
class HealthWeightRepository {
  final ConfigDataSource _configDataSource;

  HealthWeightRepository(this._configDataSource);

  bool get isExportEnabled =>
      _configDataSource.getConfigNow().healthWeightExportEnabled ?? false;

  Future<void> setExportEnabled(bool enabled) =>
      _configDataSource.setConfigHealthWeightExportEnabled(enabled);

  /// Keyed by the day the weight log files the entry under.
  Map<String, HealthWeightRecord> get records => {
    for (final MapEntry(key: day, value: text)
        in (_configDataSource.getConfigNow().healthWeightRecords ??
                const <String, String>{})
            .entries)
      day: ?HealthWeightRecord.decode(text),
  };

  /// Stores [record] for [day]; null forgets the day.
  Future<void> setRecord(String day, HealthWeightRecord? record) =>
      _configDataSource.setConfigHealthWeightRecord(day, record?.encode());
}
