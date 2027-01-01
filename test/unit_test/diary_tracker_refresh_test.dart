import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_trackers_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';

class _Config extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _NoDays extends Fake implements GetTrackedDayUsecase {
  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async => [];
}

class _NoIntakes extends Fake implements GetIntakeUsecase {
  @override
  Future<Set<String>> getDayKeysWithIntakes(int offsetTotalMinutes) async => {};
}

class _Trackers extends Fake implements GetCustomTrackersUsecase {
  String day = '2026-06-14';
  bool fails = false;

  @override
  Future<List<CustomTrackerCountsEntity>> getDayCounts() async {
    // As the boxes do while the profile is switched.
    if (fails) throw StateError('a profile switch was in progress');
    return [
      CustomTrackerCountsEntity(
        tracker: CustomTrackerEntity(
          id: 'tea',
          name: 'Tea',
          icon: CustomTrackerIcon.cup,
          createdAt: DateTime(2026),
        ),
        countByDay: {day: 1},
      ),
    ];
  }
}

void main() {
  test('a tracker refresh that fails leaves the calendar as it is, and the '
      'next one works (#1304)', () async {
    final trackers = _Trackers();
    final bloc = DiaryBloc(
      _NoDays(),
      _Config(),
      _NoIntakes(),
      getCustomTrackersUsecase: trackers,
    );
    addTearDown(bloc.close);
    Set<String> marked() =>
        (bloc.state as DiaryLoadedState).daysWithTrackerEntries;

    bloc.add(const LoadDiaryYearEvent());
    await pumpEventQueue();
    expect(marked(), {'2026-06-14'});

    trackers.fails = true;
    bloc.add(const RefreshDiaryTrackersEvent());
    // An error that escapes the bloc fails the test here.
    await pumpEventQueue();
    expect(marked(), {'2026-06-14'});

    trackers
      ..fails = false
      ..day = '2026-06-15';
    bloc.add(const RefreshDiaryTrackersEvent());
    await pumpEventQueue();
    expect(marked(), {'2026-06-15'});
  });
}
