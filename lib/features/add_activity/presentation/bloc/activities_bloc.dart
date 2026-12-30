import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/utils/search_text.dart';

part 'activities_event.dart';

part 'activities_state.dart';

class ActivitiesBloc extends Bloc<ActivitiesEvent, ActivitiesState> {
  final log = Logger('ActivitiesBloc');

  final GetPhysicalActivityUsecase _getPhysicalActivityUsecase;

  List<PhysicalActivityEntity> physicalActivities = [];

  ActivitiesBloc(this._getPhysicalActivityUsecase)
      : super(ActivitiesInitial()) {
    on<LoadActivitiesEvent>((event, emit) async {
      emit(ActivitiesLoadingState());
      try {
        physicalActivities =
            await _getPhysicalActivityUsecase.getAllPhysicalActivities();

        emit(ActivitiesLoadedState(activities: physicalActivities));
      } catch (error) {
        log.severe(error);
        emit(ActivitiesFailedState());
      }
    });
    on<SearchActivitiesEvent>((event, emit) async {
      emit(ActivitiesLoadingState());
      try {
        // Keyboards add a space after a suggested word.
        final query =
            event.searchString.trim().replaceAll(RegExp(r'\s+'), ' ');
        List<PhysicalActivityEntity> activitySuggestions = [];
        final typed = SearchText(query);
        if (typed.isEmpty) {
          activitySuggestions = physicalActivities;
        } else {
          activitySuggestions = exactFirst(
            physicalActivities,
            (activity) => SearchText(activity.getName(event.context))
                .contains(typed)
                .or(SearchText(activity.getDescription(event.context))
                    .contains(typed)),
          );
        }
        emit(ActivitiesLoadedState(activities: activitySuggestions));
      } catch (error) {
        log.severe(error);
        emit(ActivitiesFailedState());
      }
    });
  }
}
