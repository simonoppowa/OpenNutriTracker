import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_tracker_repository.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';

/// Logs, corrects and deletes the events of custom trackers (#1304).
///
/// An event changes nothing else: neither a calorie total, a goal nor a
/// streak reads it.
class CustomTrackerEventUsecase {
  final CustomTrackerRepository _repository;
  final ConfigRepository _configRepository;

  /// Seam for tests.
  final DateTime Function() _now;

  CustomTrackerEventUsecase(
    this._repository,
    this._configRepository, {
    DateTime Function() now = DateTime.now,
  }) : _now = now;

  /// Logs an event on [tracker] now and returns the Diary day it is on.
  Future<DateTime> log(CustomTrackerEntity tracker) async {
    final moment = _now();
    await _repository.addEvent(tracker.id, moment);
    final config = await _configRepository.getConfig();
    return DayBoundaryCalc.logicalDayOfMinutes(
      moment,
      config.dayStartOffsetTotalMinutes,
    );
  }

  /// Sets the date and time of day of [event] to those of [clock]. False,
  /// with nothing changed, for a time that has not come yet.
  Future<bool> move(CustomTrackerEventEntity event, DateTime clock) =>
      _repository.moveEvent(event.id, clock, latest: _now());

  Future<void> delete(CustomTrackerEventEntity event) =>
      _repository.deleteEvent(event.id);
}
