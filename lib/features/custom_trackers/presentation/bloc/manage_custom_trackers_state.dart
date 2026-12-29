part of 'manage_custom_trackers_bloc.dart';

abstract class ManageCustomTrackersState extends Equatable {
  const ManageCustomTrackersState();
}

class ManageCustomTrackersInitial extends ManageCustomTrackersState {
  @override
  List<Object?> get props => [];
}

class ManageCustomTrackersLoaded extends ManageCustomTrackersState {
  final List<CustomTrackerEntity> trackers;

  /// How many events each tracker has, over all days, by tracker id.
  final Map<String, int> eventCounts;

  const ManageCustomTrackersLoaded(this.trackers, this.eventCounts);

  @override
  List<Object?> get props => [trackers, eventCounts];
}
