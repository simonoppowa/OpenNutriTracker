import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';
import 'package:opennutritracker/core/domain/usecase/custom_tracker_event_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_trackers_usecase.dart';

part 'custom_tracker_day_event.dart';
part 'custom_tracker_day_state.dart';

/// The custom trackers on one Diary day (#1304).
///
/// Apart from `CalendarDayBloc`, so that a tap on a tracker reloads this
/// section and not the whole day.
class CustomTrackerDayBloc
    extends Bloc<CustomTrackerDayEvent, CustomTrackerDayState> {
  final GetCustomTrackersUsecase _getTrackers;
  final CustomTrackerEventUsecase _events;

  DateTime? _day;

  CustomTrackerDayBloc(this._getTrackers, this._events)
    : super(CustomTrackerDayInitial()) {
    on<LoadCustomTrackerDayEvent>((event, emit) async {
      _day = event.day;
      final trackers = await _getTrackers.getDay(event.day);
      // Loads run concurrently; only the day last asked for may be shown.
      if (event.day != _day) return;
      emit(CustomTrackerDayLoaded(event.day, trackers));
    });
  }

  /// Logs an event on [tracker] now and returns the Diary day it is on.
  Future<DateTime> log(CustomTrackerEntity tracker) async {
    final day = await _events.log(tracker);
    _reload();
    return day;
  }

  /// False, with nothing changed, when [clock] has not come yet.
  Future<bool> move(CustomTrackerEventEntity event, DateTime clock) async {
    final moved = await _events.move(event, clock);
    _reload();
    return moved;
  }

  Future<void> delete(CustomTrackerEventEntity event) async {
    await _events.delete(event);
    _reload();
  }

  /// The section may have been closed while the write ran.
  void _reload() {
    final day = _day;
    if (day != null && !isClosed) add(LoadCustomTrackerDayEvent(day));
  }
}
