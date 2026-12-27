import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_event_dbo.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// The active profile's custom trackers and their events (#1304), each in a
/// box of its own keyed by id.
class CustomTrackerDataSource {
  final HiveDBProvider _db;

  CustomTrackerDataSource(this._db);

  Box<CustomTrackerDBO> get _trackers => _db.customTrackerBox;
  Box<CustomTrackerEventDBO> get _events => _db.customTrackerEventBox;

  /// Oldest first, so a new tracker does not move the ones above it.
  List<CustomTrackerDBO> allTrackers() =>
      _trackers.values.toList()..sort((a, b) {
        final byAge = a.createdAt.compareTo(b.createdAt);
        return byAge != 0 ? byAge : a.id.compareTo(b.id);
      });

  Future<void> putTrackers(Iterable<CustomTrackerDBO> trackers) =>
      _trackers.putAll({for (final tracker in trackers) tracker.id: tracker});

  /// Deletes the tracker [id] with its events. The events go first: cut short
  /// between the two, that leaves a tracker to delete again, not events
  /// without one.
  Future<void> deleteTracker(String id) async {
    // Resolved before the await: a profile switch swaps the boxes.
    final trackers = _trackers;
    await _events.deleteAll([
      for (final event in _events.values)
        if (event.trackerId == id) event.id,
    ]);
    await trackers.delete(id);
  }

  /// The events of the stored trackers, in the order they were logged. That
  /// order is the stored moment's: after a flight west a later event can show
  /// an earlier clock.
  List<CustomTrackerEventDBO> allEvents() =>
      _events.values
          .where((event) => _trackers.containsKey(event.trackerId))
          .toList()
        ..sort((a, b) => a.dateTime.compareTo(b.dateTime));

  CustomTrackerEventDBO? event(String id) => _events.get(id);

  /// Stores [events], less those whose tracker is not stored.
  Future<void> putEvents(Iterable<CustomTrackerEventDBO> events) =>
      _events.putAll({
        for (final event in events)
          if (_trackers.containsKey(event.trackerId)) event.id: event,
      });

  Future<void> deleteEvent(String id) => _events.delete(id);
}
