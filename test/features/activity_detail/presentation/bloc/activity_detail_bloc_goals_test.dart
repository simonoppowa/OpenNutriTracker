import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_custom_activity_template_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_activity_templates_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';

import '../../../../fixture/physical_activity_entity_fixtures.dart';
import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

class _FakeGetUser extends Fake implements GetUserUsecase {}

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

class _FakeAddTemplate extends Fake
    implements AddCustomActivityTemplateUsecase {}

class _FakeGetTemplates extends Fake
    implements GetCustomActivityTemplatesUsecase {}

/// #642: adding an activity from its detail screen raises the day's calorie
/// goal, and its macro goals only when they are a share of it.
void main() {
  final day = DateTime(2026, 10, 4);
  var boxTag = 0;

  late Box<TrackedDayDBO> trackedDayBox;
  late Box<UserActivityDBO> activityBox;
  late ConfigDataSource config;
  late ActivityDetailBloc bloc;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    final tag = boxTag++;
    Future<Box<T>> open<T>(String name) => Hive.openBox<T>(
      'activity_detail_goals_${name}_$tag',
      bytes: Uint8List(0),
    );
    trackedDayBox = await open<TrackedDayDBO>('day');
    activityBox = await open<UserActivityDBO>('activity');
    final db = FakeHiveDBProvider(
      configBox: await open<ConfigDBO>('config'),
      trackedDayBox: trackedDayBox,
      userActivityBox: activityBox,
    );
    config = ConfigDataSource(db);
    await config.initializeConfig();
    bloc = ActivityDetailBloc(
      _FakeGetUser(),
      AddUserActivityUsecase(
        UserActivityRepository(UserActivityDataSource(db)),
      ),
      AddTrackedDayUsecase(TrackedDayRepository(TrackedDayDataSource(db))),
      _FakeKcalGoal(),
      GetMacroGoalUsecase(ConfigRepository(config)),
      _FakeAddTemplate(),
      _FakeGetTemplates(),
    );
  });

  tearDown(() => bloc.close());

  Future<void> addRide() => bloc.persistActivity(
    '30',
    400,
    PhysicalActivityFixtures.moderateBicycling,
    day,
  );

  void expectGoals(double carbs, double protein, double fat) {
    final row = trackedDayBox.values.single;
    expect(activityBox, hasLength(1));
    expect(row.calorieGoal, 2400);
    expect(row.carbsGoal, closeTo(carbs, 1e-9));
    expect(row.proteinGoal, closeTo(protein, 1e-9));
    expect(row.fatGoal, closeTo(fat, 1e-9));
  }

  for (final hasRow in [false, true]) {
    group(hasRow ? 'on a day with a row' : 'on a day without a row', () {
      Future<void> createRow(double carbs, double protein, double fat) async {
        if (!hasRow) return;
        await trackedDayBox.put(
          '2026-10-04',
          TrackedDayDBO(
            day: day,
            calorieGoal: 2000,
            caloriesTracked: 0,
            carbsGoal: carbs,
            proteinGoal: protein,
            fatGoal: fat,
            macroGoalsInGrams: config.getConfigNow().userMacroGoalsInGrams,
          ),
        );
      }

      test('percentage goals rise with the activity', () async {
        await createRow(300, 75, 2000 * 0.25 / 9);
        await addRide();
        expectGoals(360, 90, 2400 * 0.25 / 9);
      });

      test('gram goals do not', () async {
        await config.setConfigMacroGoalGrams(20, 120, 140);
        await createRow(20, 120, 140);
        await addRide();
        expectGoals(20, 120, 140);
      });
    });
  }
}
