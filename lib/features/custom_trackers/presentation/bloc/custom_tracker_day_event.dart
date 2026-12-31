part of 'custom_tracker_day_bloc.dart';

abstract class CustomTrackerDayEvent extends Equatable {
  const CustomTrackerDayEvent();
}

class LoadCustomTrackerDayEvent extends CustomTrackerDayEvent {
  final DateTime day;

  const LoadCustomTrackerDayEvent(this.day);

  @override
  List<Object?> get props => [day];
}
