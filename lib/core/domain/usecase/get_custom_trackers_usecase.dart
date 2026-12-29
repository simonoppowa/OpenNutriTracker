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
}
