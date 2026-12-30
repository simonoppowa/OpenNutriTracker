import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/set_day_boundary_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';

import '../../../../fixture/physical_activity_entity_fixtures.dart';
import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

class _FakeKcalGoal extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async => 2000;
}

/// Stops once the last goal has been read and before the row is written.
class _PausedMacroGoal extends GetMacroGoalUsecase {
  _PausedMacroGoal(super.configRepository);

  final goalsRead = Completer<void>();
  final writeRow = Completer<void>();

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async {
    final goal = await super.getProteinsGoal(totalCalorieGoal);
    goalsRead.complete();
    await writeRow.future;
    return goal;
  }
}

class _FakeCache extends Fake implements RemoteSearchCacheDataSource {}

class _FakeGetTrackedDay extends Fake implements GetTrackedDayUsecase {}

class _FakeSetDayBoundary extends Fake implements SetDayBoundaryUsecase {}

/// #642: a day's macro goals and the mode they were set in belong together,
/// also when OK in the macro dialog lands while an imported workout creates
/// the row of a past day.
void main() {
  final day = DateTime(2026, 10, 4);
  final workout = UserActivityEntity(
    'workout',
    30,
    400,
    DateTime(2026, 10, 4, 18),
    PhysicalActivityFixtures.moderateBicycling,
    externalId: 'record-1',
  );
  var boxTag = 0;

  late Box<TrackedDayDBO> trackedDayBox;
  late ConfigDataSource config;
  late _PausedMacroGoal macroGoal;
  late LogUserActivityUsecase logActivity;
  late SettingsBloc bloc;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    final tag = boxTag++;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('macro_goals_lock_${name}_$tag', bytes: Uint8List(0));
    trackedDayBox = await open<TrackedDayDBO>('day');
    final db = FakeHiveDBProvider(
      configBox: await open<ConfigDBO>('config'),
      trackedDayBox: trackedDayBox,
      userActivityBox: await open<UserActivityDBO>('activity'),
    );
    config = ConfigDataSource(db);
    await config.initializeConfig();
    final configRepository = ConfigRepository(config);
    final addTrackedDay = AddTrackedDayUsecase(
      TrackedDayRepository(TrackedDayDataSource(db)),
    );
    macroGoal = _PausedMacroGoal(configRepository);
    logActivity = LogUserActivityUsecase(
      AddUserActivityUsecase(
        UserActivityRepository(UserActivityDataSource(db)),
      ),
      addTrackedDay,
      _FakeKcalGoal(),
      macroGoal,
    );
    bloc = SettingsBloc(
      GetConfigUsecase(configRepository),
      AddConfigUsecase(configRepository),
      addTrackedDay,
      _FakeKcalGoal(),
      macroGoal,
      _FakeCache(),
      _FakeGetTrackedDay(),
      _FakeSetDayBoundary(),
    );
  });

  tearDown(() => bloc.close());

  /// Runs [save] while the workout has read the goals for its day's row but
  /// not written it yet.
  Future<TrackedDayDBO> saveDuringImport(Future<void> Function() save) async {
    final logged = logActivity.logActivity(workout, day: day);
    await macroGoal.goalsRead.future;
    final saved = save();
    await pumpEventQueue();
    macroGoal.writeRow.complete();
    await Future.wait([logged, saved]);
    return trackedDayBox.values.single;
  }

  test('switching to grams does not mark percentage goals as grams', () async {
    final row = await saveDuringImport(
      () => bloc.setMacroGramGoals(20, 120, 140),
    );

    expect(row.macroGoalsInGrams, isFalse);
    expect(row.carbsGoal, 360, reason: 'the workout still raises them');
    expect(row.proteinGoal, 90);
    expect(config.getConfigNow().userMacroGoalsInGrams, isTrue);
  });

  test(
    'switching to percentages does not mark gram goals as percentages',
    () async {
      await config.setConfigMacroGoalGrams(20, 120, 140);

      final row = await saveDuringImport(() => bloc.setMacroGoals(50, 30, 20));

      expect(row.macroGoalsInGrams, isTrue);
      expect(row.carbsGoal, 20, reason: 'the workout must not raise them');
      expect(row.proteinGoal, 120);
      expect(row.fatGoal, 140);
      final saved = config.getConfigNow();
      expect(saved.userMacroGoalsInGrams, isFalse);
      expect(saved.userCarbGoalPct, 0.5);
    },
  );

  test('goals saved during a profile switch do not reach the next '
      'profile', () async {
    final switched = Completer<void>();
    final switching = withProfileSwitchLock(() => switched.future);
    await pumpEventQueue();

    final saves = [
      bloc.setMacroGramGoals(20, 120, 140),
      bloc.setMacroGoals(50, 30, 20),
    ];
    switched.complete();
    await Future.wait([switching, ...saves]);

    expect(config.getConfigNow().userCarbGoalGrams, isNull);
    expect(config.getConfigNow().userCarbGoalPct, isNull);
  });
}
