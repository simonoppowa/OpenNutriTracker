part of 'diary_bloc.dart';

abstract class DiaryState extends Equatable {
  const DiaryState();
}

class DiaryInitial extends DiaryState {
  @override
  List<Object> get props => [];
}

class DiaryLoadingState extends DiaryState {
  @override
  List<Object?> get props => [];
}

/// The data could not be read. Nothing from an earlier load is kept.
class DiaryFailedState extends DiaryState {
  @override
  List<Object?> get props => [];
}

class DiaryLoadedState extends DiaryState {
  final Map<String, TrackedDayEntity> trackedDayMap;
  final bool usesImperialUnits;
  final bool showMealMacros;
  final bool showActivityTracking;

  /// #1304: whether the day view lists the custom trackers.
  final bool showCustomTrackers;

  /// #1304: how often each custom tracker was logged on each day. Empty while
  /// they are switched off.
  final List<CustomTrackerCountsEntity> trackerCounts;

  /// The keys of the days with at least one entry logged, which are the
  /// days the calendar marks.
  final Set<String> daysWithEntries;

  const DiaryLoadedState(
    this.trackedDayMap,
    this.usesImperialUnits, {
    this.showMealMacros = true,
    this.showActivityTracking = true,
    this.showCustomTrackers = false,
    this.daysWithEntries = const {},
    this.trackerCounts = const [],
  });

  /// The keys of the days with an entry on any custom tracker.
  Set<String> get daysWithTrackerEntries => {
    for (final counts in trackerCounts) ...counts.countByDay.keys,
  };

  DiaryLoadedState withTrackerCounts(
    List<CustomTrackerCountsEntity> trackerCounts,
  ) => DiaryLoadedState(
    trackedDayMap,
    usesImperialUnits,
    showMealMacros: showMealMacros,
    showActivityTracking: showActivityTracking,
    showCustomTrackers: showCustomTrackers,
    daysWithEntries: daysWithEntries,
    trackerCounts: trackerCounts,
  );

  @override
  List<Object?> get props => [
        trackedDayMap,
        usesImperialUnits,
        showMealMacros,
        showActivityTracking,
        showCustomTrackers,
        daysWithEntries,
        trackerCounts,
      ];
}
