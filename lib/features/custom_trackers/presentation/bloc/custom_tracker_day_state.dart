part of 'custom_tracker_day_bloc.dart';

abstract class CustomTrackerDayState extends Equatable {
  const CustomTrackerDayState();
}

class CustomTrackerDayInitial extends CustomTrackerDayState {
  @override
  List<Object?> get props => [];
}

class CustomTrackerDayLoaded extends CustomTrackerDayState {
  final DateTime day;
  final List<CustomTrackerDayEntity> trackers;

  const CustomTrackerDayLoaded(this.day, this.trackers);

  @override
  List<Object?> get props => [day, trackers];
}
