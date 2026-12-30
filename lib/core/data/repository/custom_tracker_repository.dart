import 'package:opennutritracker/core/data/data_source/custom_tracker_data_source.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_event_dbo.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';

class CustomTrackerRepository {
  /// The trackers' files in a JSON backup, see `docs/export-format.md`.
  static const trackersFileName = 'custom_trackers.json';
  static const eventsFileName = 'custom_tracker_events.json';

  final CustomTrackerDataSource _dataSource;

  CustomTrackerRepository(this._dataSource);

  List<CustomTrackerEntity> getTrackers() =>
      _dataSource.allTrackers().map(CustomTrackerEntity.fromDBO).toList();

  Future<void> saveTracker(CustomTrackerEntity tracker) =>
      _dataSource.putTrackers([CustomTrackerDBO.fromEntity(tracker)]);

  /// Deletes the tracker [id] with everything logged on it.
  Future<void> deleteTracker(String id) => _dataSource.deleteTracker(id);

  /// How many events each tracker has, over all days. A tracker without any
  /// is not in the map.
  Map<String, int> eventCounts() {
    final counts = <String, int>{};
    for (final event in _dataSource.allEvents()) {
      counts.update(event.trackerId, (n) => n + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  /// Every tracker with its events on the Diary day [day], given the "Day
  /// starts at" boundary [dayStartMinutes].
  List<CustomTrackerDayEntity> getDay(DateTime day, int dayStartMinutes) {
    final events = <String, List<CustomTrackerEventEntity>>{};
    for (final event in _dataSource.allEvents()) {
      // A clock reading even at 00:00 sharp, which the time picker can set.
      final onDay = DayBoundaryCalc.isMomentInLogicalDayMinutes(
        day,
        event.loggedWallClock,
        dayStartMinutes,
        clockReading: true,
      );
      if (!onDay) continue;
      (events[event.trackerId] ??= []).add(
        CustomTrackerEventEntity.fromDBO(event),
      );
    }
    return [
      for (final tracker in getTrackers())
        CustomTrackerDayEntity(
          tracker: tracker,
          events: events[tracker.id] ?? const [],
        ),
    ];
  }

  /// Every tracker with its number of events on each Diary day, given the "Day
  /// starts at" boundary [dayStartMinutes]. The days are those of [getDay].
  List<CustomTrackerCountsEntity> getDayCounts(int dayStartMinutes) {
    final counts = <String, Map<String, int>>{};
    for (final event in _dataSource.allEvents()) {
      final day = DayBoundaryCalc.dayKeyOf(
        event.loggedWallClock,
        dayStartMinutes,
        clockReading: true,
      );
      (counts[event.trackerId] ??= {}).update(
        day,
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
    return [
      for (final tracker in getTrackers())
        CustomTrackerCountsEntity(
          tracker: tracker,
          countByDay: counts[tracker.id] ?? const {},
        ),
    ];
  }

  Future<void> addEvent(String trackerId, DateTime moment) =>
      _dataSource.putEvents([
        CustomTrackerEventDBO.at(
          moment,
          id: IdGenerator.getUniqueID(),
          trackerId: trackerId,
        ),
      ]);

  /// Sets the clock of the event [id] to the date and time of day of [clock].
  /// False, with nothing changed, when that is after [latest].
  Future<bool> moveEvent(
    String id,
    DateTime clock, {
    required DateTime latest,
  }) async {
    final moved = _dataSource.event(id)?.withClock(clock);
    if (moved == null) return true;
    if (moved.dateTime.isAfter(latest)) return false;
    await _dataSource.putEvents([moved]);
    return true;
  }

  Future<void> deleteEvent(String id) => _dataSource.deleteEvent(id);

  List<CustomTrackerDBO> getAllTrackersDBO() => _dataSource.allTrackers();

  /// Never an event without its tracker, which [checkBackup] would reject.
  List<CustomTrackerEventDBO> getAllEventsDBO() => _dataSource.allEvents();

  /// Throws a [FormatException] when a backup's [events] name a tracker that
  /// is not among its [trackers]: they could not be shown.
  static void checkBackup(
    List<CustomTrackerDBO> trackers,
    List<CustomTrackerEventDBO> events,
  ) {
    final ids = {for (final tracker in trackers) tracker.id};
    for (final event in events) {
      if (!ids.contains(event.trackerId)) {
        throw FormatException('No such tracker', event.trackerId);
      }
    }
  }

  /// Merges a backup's [trackers] and [events] into what is stored. A row
  /// replaces the one with its id. A tracker whose id is new but whose name is
  /// taken is the same tracker created again, after a reset for example, so
  /// its events join the stored one.
  Future<void> restoreBackup(
    List<CustomTrackerDBO> trackers,
    List<CustomTrackerEventDBO> events,
  ) async {
    final merged = {
      for (final tracker in _dataSource.allTrackers()) tracker.id: tracker,
    };
    final storedIds = merged.keys.toSet();
    // Before the names are compared, since a row can rename a stored tracker.
    for (final tracker in trackers) {
      if (storedIds.contains(tracker.id)) merged[tracker.id] = tracker;
    }
    final joined = <String, String>{};
    for (final tracker in trackers) {
      if (merged.containsKey(tracker.id)) continue;
      final sameName = merged.values
          .where(
            (other) => CustomTrackerEntity.isSameName(other.name, tracker.name),
          )
          .firstOrNull;
      if (sameName == null) {
        merged[tracker.id] = tracker;
      } else {
        joined[tracker.id] = sameName.id;
      }
    }
    // The stored instances are left where they are: Hive refuses to put one
    // object under two keys, and they have not changed.
    await _dataSource.putTrackers(
      trackers.where((tracker) => identical(merged[tracker.id], tracker)),
    );
    await _dataSource.putEvents([
      for (final event in events)
        event.withTracker(joined[event.trackerId] ?? event.trackerId),
    ]);
  }
}
