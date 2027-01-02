import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_event_dbo.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';

/// One time a custom tracker was tapped (#1304).
class CustomTrackerEventEntity extends Equatable {
  final String id;

  /// The date and time of day the clock showed where the event was logged.
  final DateTime loggedAt;

  const CustomTrackerEventEntity({required this.id, required this.loggedAt});

  factory CustomTrackerEventEntity.fromDBO(CustomTrackerEventDBO dbo) =>
      CustomTrackerEventEntity(id: dbo.id, loggedAt: dbo.loggedDateTime);

  @override
  List<Object?> get props => [id, loggedAt];
}

/// A custom tracker with what was logged on it on one day.
class CustomTrackerDayEntity extends Equatable {
  final CustomTrackerEntity tracker;

  /// In the order they were logged.
  final List<CustomTrackerEventEntity> events;

  const CustomTrackerDayEntity({required this.tracker, required this.events});

  @override
  List<Object?> get props => [tracker, events];
}

/// A custom tracker with how often it was logged on each day.
class CustomTrackerCountsEntity extends Equatable {
  final CustomTrackerEntity tracker;

  /// By `DayBoundaryCalc.dayKeyOf`. A day without an entry is not in the map
  /// rather than 0: nobody knows whether anything happened on it.
  final Map<String, int> countByDay;

  const CustomTrackerCountsEntity({
    required this.tracker,
    required this.countByDay,
  });

  @override
  List<Object?> get props => [tracker, countByDay];
}
