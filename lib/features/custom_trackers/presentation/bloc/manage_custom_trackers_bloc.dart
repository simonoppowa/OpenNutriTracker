import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_custom_tracker_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_trackers_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_custom_tracker_usecase.dart';

part 'manage_custom_trackers_event.dart';
part 'manage_custom_trackers_state.dart';

/// The list of custom trackers, for creating, renaming and deleting them.
class ManageCustomTrackersBloc
    extends Bloc<ManageCustomTrackersEvent, ManageCustomTrackersState> {
  final GetCustomTrackersUsecase _getTrackers;
  final SaveCustomTrackerUsecase _saveTracker;
  final DeleteCustomTrackerUsecase _deleteTracker;

  ManageCustomTrackersBloc(
    this._getTrackers,
    this._saveTracker,
    this._deleteTracker,
  ) : super(ManageCustomTrackersInitial()) {
    on<LoadCustomTrackersEvent>((event, emit) {
      emit(
        ManageCustomTrackersLoaded(
          _getTrackers.getTrackers(),
          _getTrackers.getEventCounts(),
        ),
      );
    });
  }

  Future<SaveCustomTrackerResult> save({
    required String name,
    required CustomTrackerIcon icon,
    CustomTrackerEntity? existing,
  }) async {
    final result = await _saveTracker.save(
      name: name,
      icon: icon,
      existing: existing,
    );
    _reload();
    return result;
  }

  Future<void> delete(CustomTrackerEntity tracker) async {
    await _deleteTracker.delete(tracker);
    _reload();
  }

  /// The screen may have been left while the write ran.
  void _reload() {
    if (!isClosed) add(const LoadCustomTrackersEvent());
  }
}
