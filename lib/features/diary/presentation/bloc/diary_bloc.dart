import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_trackers_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

part 'diary_event.dart';

part 'diary_state.dart';

class DiaryBloc extends Bloc<DiaryEvent, DiaryState> {
  final GetTrackedDayUsecase _getDayTrackedUsecase;
  final GetConfigUsecase _getConfigUsecase;
  final GetIntakeUsecase _getIntakeUsecase;
  // Optional only so that tests which build the bloc without it, here and in
  // open pull requests, keep compiling. The app always passes it.
  final GetCustomTrackersUsecase? _getCustomTrackersUsecase;

  DateTime currentDay = DateTime.now();

  /// Counts the loads, which run side by side: only the latest may show its
  /// result, or a slow one would bring back an older calendar.
  int _latestLoad = 0;

  DiaryBloc(
    this._getDayTrackedUsecase,
    this._getConfigUsecase,
    this._getIntakeUsecase, {
    GetCustomTrackersUsecase? getCustomTrackersUsecase,
  })
      : _getCustomTrackersUsecase = getCustomTrackersUsecase,
        super(DiaryInitial()) {
    Future<void> loadYear(int load, Emitter<DiaryState> emit) async {
      final config = await _getConfigUsecase.getConfig();
      // Before [currentDay], which the page reads on its own.
      if (load != _latestLoad) return;
      final usesImperialUnits = config.usesImperialFoodUnits;
      final showMealMacros = config.showMealMacros;
      final showActivityTracking = config.showActivityTracking;

      // #139: pin currentDay to the user's logical "today" so the
      // diary calendar's today-marker shifts with the configured boundary.
      // Follow-up: total minutes lets a 04:30 boundary land precisely.
      currentDay = DayBoundaryCalc.currentLogicalDayMinutes(
        config.dayStartOffsetTotalMinutes,
      );
      // #292: Extended to match calendar range (5 years back)
      const yearDuration = Duration(days: 365 * 5);

      final trackedDays = await _getDayTrackedUsecase.getTrackedDaysByRange(
        currentDay.subtract(yearDuration),
        currentDay.add(yearDuration),
      );

      final trackedDaysMap = {
        for (var trackedDay in trackedDays)
          trackedDay.day.toParsedDay(): trackedDay,
      };

      // The calendar marks a day by what is logged on it, not by its row:
      // a row stays for its goals when a boundary move empties its day.
      final daysWithEntries = await _getIntakeUsecase.getDayKeysWithIntakes(
        config.dayStartOffsetTotalMinutes,
      );
      final trackerCounts = await _trackerCounts();

      if (load != _latestLoad) return;
      emit(DiaryLoadedState(
        trackedDaysMap,
        usesImperialUnits,
        daysWithEntries: daysWithEntries,
        showMealMacros: showMealMacros,
        showActivityTracking: showActivityTracking,
        showCustomTrackers: config.customTrackersEnabled,
        trackerCounts: trackerCounts,
      ));
    }

    on<RefreshDiaryTrackersEvent>((event, emit) async {
      try {
        final trackerCounts = await _trackerCounts();
        // A load that is running, or that finished meanwhile, reads them
        // itself.
        final loaded = state;
        if (loaded is DiaryLoadedState) {
          emit(loaded.withTrackerCounts(trackerCounts));
        }
      } catch (error, stackTrace) {
        // The calendar stays as it is. During a profile switch the boxes
        // cannot be read, and the load after it reads the new profile's.
        Logger(
          'DiaryBloc',
        ).severe('Refreshing the custom trackers failed', error, stackTrace);
        Sentry.captureException(error, stackTrace: stackTrace);
      }
    });

    on<LoadDiaryYearEvent>((event, emit) async {
      final load = ++_latestLoad;
      emit(DiaryLoadingState());
      try {
        await loadYear(load, emit);
      } catch (error, stackTrace) {
        Logger(
          'DiaryBloc',
        ).severe('Loading the Diary failed', error, stackTrace);
        // Caught here, it no longer reaches crash reports on its own.
        Sentry.captureException(error, stackTrace: stackTrace);
        if (load == _latestLoad) emit(DiaryFailedState());
      }
    });
  }

  Future<List<CustomTrackerCountsEntity>> _trackerCounts() async =>
      await _getCustomTrackersUsecase?.getDayCounts() ?? const [];

  void updateHomePage() {
    locator<HomeBloc>().add(const LoadItemsEvent());
  }
}
