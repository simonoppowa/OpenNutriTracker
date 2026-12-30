import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_tracker_repository.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';

class GetCustomTrackersUsecase {
  final CustomTrackerRepository _repository;
  final ConfigRepository _configRepository;

  GetCustomTrackersUsecase(this._repository, this._configRepository);

  List<CustomTrackerEntity> getTrackers() => _repository.getTrackers();

  /// How many events each tracker has, over all days, by tracker id.
  Map<String, int> getEventCounts() => _repository.eventCounts();

  /// Every tracker with its events on the Diary day [day], under the
  /// configured "Day starts at".
  Future<List<CustomTrackerDayEntity>> getDay(DateTime day) async {
    final config = await _configRepository.getConfig();
    return _repository.getDay(day, config.dayStartOffsetTotalMinutes);
  }

  /// Every tracker with its number of events on each Diary day, for what looks
  /// at more than one day. Empty while the trackers are switched off, so that
  /// nothing outside the Diary's section shows them either.
  Future<List<CustomTrackerCountsEntity>> getDayCounts() async {
    final config = await _configRepository.getConfig();
    if (!config.customTrackersEnabled) return const [];
    return _repository.getDayCounts(config.dayStartOffsetTotalMinutes);
  }
}
