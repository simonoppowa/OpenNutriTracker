part of 'manage_custom_trackers_bloc.dart';

abstract class ManageCustomTrackersEvent extends Equatable {
  const ManageCustomTrackersEvent();
}

class LoadCustomTrackersEvent extends ManageCustomTrackersEvent {
  const LoadCustomTrackersEvent();

  @override
  List<Object?> get props => [];
}
