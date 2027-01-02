import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activities_usecase.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_custom_activity_template_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_activity_templates_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/activity_detail/activity_detail_screen.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/physical_activity_entity_fixtures.dart';
import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/test_l10n.dart';

/// An activity that was not stored must not be reported as added, as for
/// foods in `MealDetailBloc.addIntake`.
void main() {
  group('persistActivity', () {
    final day = DateTime.utc(2026, 10, 14);
    late Directory folder;
    late Box<UserActivityDBO> activities;
    late Box<TrackedDayDBO> days;
    late _FailingAddTrackedDay addTrackedDay;
    late _FailingDelete deleteActivity;
    late ConfigDataSource config;
    late ActivityDetailBloc bloc;

    setUpAll(registerHiveAdaptersOnce);

    setUp(() async {
      folder = await Directory.systemTemp.createTemp('activity_not_stored');
      Hive.init(folder.path);
      activities = await Hive.openBox('activities');
      days = await Hive.openBox('days');
      await days.put(
        '2026-10-14',
        TrackedDayDBO(
          day: day,
          calorieGoal: 1800,
          caloriesTracked: 500,
          carbsGoal: 200,
          fatGoal: 60,
          proteinGoal: 90,
        ),
      );
      final db = FakeHiveDBProvider(
        userActivityBox: activities,
        trackedDayBox: days,
        configBox: await Hive.openBox<ConfigDBO>('config'),
      );
      final activityRepository = UserActivityRepository(
        UserActivityDataSource(db),
      );
      final dayRepository = TrackedDayRepository(TrackedDayDataSource(db));
      addTrackedDay = _FailingAddTrackedDay(dayRepository);
      config = ConfigDataSource(db);
      deleteActivity = _FailingDelete(
        activityRepository,
        ConfigRepository(config),
      );
      bloc = ActivityDetailBloc(
        _FakeGetUser(),
        AddUserActivityUsecase(activityRepository),
        addTrackedDay,
        _FakeGetKcalGoal(),
        _FakeGetMacroGoal(),
        _FakeAddTemplate(),
        _FakeGetTemplates(),
        addUserActivities: AddUserActivitiesUsecase(activityRepository),
        getTrackedDay: GetTrackedDayUsecase(dayRepository),
        deleteUserActivity: deleteActivity,
      );
    });

    tearDown(() async {
      await bloc.close();
      await Hive.close();
      await folder.delete(recursive: true);
    });

    Future<bool> persist() => bloc.persistActivity(
      '30',
      300,
      PhysicalActivityFixtures.moderateBicycling,
      day,
    );

    // What Apple Health or Health Connect measured is never sent anywhere,
    // so a copy has to stay known as theirs. Not under the record's own id:
    // the importer would take the copy for the record.
    test('a copy of an imported workout keeps what was reported', () async {
      UserActivityEntity workout({double? reported}) => UserActivityEntity(
        'w',
        30,
        200,
        day,
        PhysicalActivityFixtures.moderateBicycling,
        externalId: reported == null ? null : 'hc-1',
        sourceReportedKcal: reported,
      );
      await bloc.copyActivities([workout(reported: 400), workout()], day);
      await bloc.persistActivity(
        '30',
        300,
        PhysicalActivityFixtures.moderateBicycling,
        day,
        sourceReportedKcal: 500,
      );

      final stored = activities.values;
      expect(stored.map((a) => a.sourceReportedKcal), [400, null, 500]);
      expect(stored.map((a) => a.externalId), [null, null, null]);
    });

    test('completes with true once it is stored', () async {
      expect(await persist(), isTrue);
      expect(activities.values, hasLength(1));
      expect(days.values.single.calorieGoal, 2100);
    });

    test('completes with false, and stores nothing, behind a profile '
        'switch', () async {
      final switched = withProfileSwitchLock(() async {});
      expect(await persist(), isFalse);
      await switched;

      expect(activities.values, isEmpty);
      expect(days.values.single.calorieGoal, 1800);
    });

    for (final (step, fail) in [
      ('calorie', () => addTrackedDay.failCalories = true),
      ('macro', () => addTrackedDay.failMacros = true),
    ]) {
      test('a failed $step goal update leaves nothing for a retry to '
          'double', () async {
        fail();

        await expectLater(persist(), throwsStateError);
        expect(activities.values, isEmpty);
        final row = days.values.single;
        expect(row.calorieGoal, 1800);
        expect(row.carbsGoal, 200);
        expect(row.fatGoal, 60);
        expect(row.proteinGoal, 90);
        expect(row.caloriesTracked, 500);

        expect(await persist(), isTrue);
        expect(activities.values, hasLength(1));
        expect(days.values.single.calorieGoal, 2100);
      });

      test('an activity that a failed $step goal update could not take back '
          'keeps its goal credit, and the error says it is there', () async {
        fail();
        deleteActivity.fail = true;

        await expectLater(
          persist(),
          throwsA(
            isA<ActivityNotUndoneException>().having(
              (e) => e.cause,
              'cause',
              isStateError,
            ),
          ),
        );

        expect(activities.values, hasLength(1));
        final row = days.values.single;
        expect(row.calorieGoal, 2100);
        expect(row.carbsGoal, 200 + MacroCalc.getTotalCarbsGoal(300));
        expect(row.fatGoal, 60 + MacroCalc.getTotalFatsGoal(300));
        expect(row.proteinGoal, 90 + MacroCalc.getTotalProteinsGoal(300));
      });
    }

    // Its goal already holds the movement Apple Health measured, so nothing
    // was added that would have to go back (#1756).
    for (final keepsActivity in [false, true]) {
      test('a day whose goal came from active energy keeps goals and marker '
          'after a failed save'
          '${keepsActivity ? ' that left the activity behind' : ''}', () async {
        await (days.values.single..goalFromActiveEnergy = true).save();
        addTrackedDay.failCalories = true;
        deleteActivity.fail = keepsActivity;

        await expectLater(
          persist(),
          keepsActivity
              ? throwsA(isA<ActivityNotUndoneException>())
              : throwsStateError,
        );

        expect(activities.values, hasLength(keepsActivity ? 1 : 0));
        final row = days.values.single;
        expect(row.goalFromActiveEnergy, isTrue);
        expect(row.calorieGoal, 1800);
        expect(row.carbsGoal, 200);
        expect(row.fatGoal, 60);
        expect(row.proteinGoal, 90);
      });
    }

    // The day keeps the mode its goals were set in, or a later delete would
    // take off the wrong share (#642).
    test('a percentage day stays one after a failed save under gram '
        'goals', () async {
      await config.setConfigMacroGoalGrams(20, 120, 140);
      addTrackedDay.failCalories = true;

      await expectLater(persist(), throwsStateError);

      expect(days.values.single.macroGoalsInGrams, isNot(true));
      expect(days.values.single.carbsGoal, 200);
    });

    test('macro goals the day never had stay unset after a failed '
        'save', () async {
      final row = days.values.single
        ..carbsGoal = null
        ..fatGoal = null
        ..proteinGoal = null;
      await row.save();
      addTrackedDay.failMacros = true;

      await expectLater(persist(), throwsStateError);

      expect(days.values.single.carbsGoal, isNull);
      expect(days.values.single.fatGoal, isNull);
      expect(days.values.single.proteinGoal, isNull);
    });

    test('the macro goals go back even if the calorie goal cannot', () async {
      addTrackedDay
        ..failMacros = true
        ..failRestore = true;

      await expectLater(persist(), throwsStateError);

      expect(activities.values, isEmpty);
      final row = days.values.single;
      expect(row.carbsGoal, 200);
      expect(row.fatGoal, 60);
      expect(row.proteinGoal, 90);
    });
  });

  group('the activity page', () {
    late _FakeActivityDetailBloc bloc;
    late ReloadRecorder reloads;

    setUp(() {
      bloc = _FakeActivityDetailBloc();
      locator.registerSingleton<ActivityDetailBloc>(bloc);
      reloads = ReloadRecorder()
        ..register()
        ..registerHome();
    });

    tearDown(() async => locator.reset());

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(
        ChangeNotifierProvider<EnergyUnitProvider>(
          create: (_) => EnergyUnitProvider(),
          child: MaterialApp(
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: const Scaffold(body: Text('main screen')),
            onGenerateRoute: (_) => MaterialPageRoute(
              settings: RouteSettings(
                arguments: ActivityDetailScreenArguments(
                  PhysicalActivityFixtures.moderateBicycling,
                  DateTime(2026, 10, 14),
                ),
              ),
              builder: (_) => const ActivityDetailScreen(),
            ),
          ),
        ),
      );
      tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('detail');
      // The page keeps its spinner, so this never settles.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.enterText(
        find.descendant(
          of: find.bySemanticsIdentifier('activity-detail-quantity-input'),
          matching: find.byType(EditableText),
        ),
        '30',
      );
    }

    Future<void> tapAdd(WidgetTester tester) async {
      await tester.tap(
        find.bySemanticsIdentifier('activity-detail-add-button'),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    /// The snackbar lies over Add until it times out.
    Future<void> waitOutSnackBar(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.byType(SnackBar), findsNothing);
    }

    testWidgets('says so when a profile switch overtook the write, and '
        'can try again', (tester) async {
      await open(tester);

      final otherWrite = Completer<void>();
      unawaited(withTrackedDayLock(() => otherWrite.future));
      final switched = withProfileSwitchLock(() async {});
      await tapAdd(tester);
      expect(find.byType(SnackBar), findsNothing);
      otherWrite.complete();
      await switched;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(bloc.stored, 0);
      expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
      expect(find.text(l10nEn.infoAddedActivityLabel), findsNothing);
      expect(find.byType(ActivityDetailScreen), findsOneWidget);
      expect(reloads.log, isEmpty);

      await waitOutSnackBar(tester);
      await tapAdd(tester);
      expect(bloc.stored, 1);
      expect(find.byType(ActivityDetailScreen), findsNothing);
      expect(reloads.diaryReloaded, isTrue);
    });

    testWidgets('says so when the write failed, and can try again', (
      tester,
    ) async {
      await open(tester);

      bloc.fail = true;
      await tapAdd(tester);

      expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsOneWidget);
      expect(find.text(l10nEn.infoAddedActivityLabel), findsNothing);
      expect(find.byType(ActivityDetailScreen), findsOneWidget);
      expect(reloads.log, isEmpty);

      bloc.fail = false;
      await waitOutSnackBar(tester);
      await tapAdd(tester);
      expect(bloc.stored, 1);
      expect(find.byType(ActivityDetailScreen), findsNothing);
    });

    testWidgets('does not say that nothing was added when the activity could '
        'not be taken back, and shows it', (tester) async {
      await open(tester);

      bloc.notUndone = true;
      await tapAdd(tester);

      expect(find.text(l10nEn.copyToProfileFailedSnackbar), findsOneWidget);
      expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsNothing);
      expect(find.text(l10nEn.infoAddedActivityLabel), findsNothing);
      expect(find.byType(ActivityDetailScreen), findsOneWidget);
      expect(reloads.diaryReloaded, isTrue);
    });
  });
}

/// Fails once where told to, after the row has already been changed.
class _FailingAddTrackedDay extends AddTrackedDayUsecase {
  bool failCalories = false;
  bool failMacros = false;
  bool failRestore = false;

  _FailingAddTrackedDay(super.repository);

  @override
  Future<void> updateDayCalorieGoal(DateTime day, double calorieGoal) async {
    if (failRestore) throw StateError('disk full');
    await super.updateDayCalorieGoal(day, calorieGoal);
  }

  @override
  Future<void> increaseDayCalorieGoal(DateTime day, double amount) async {
    await super.increaseDayCalorieGoal(day, amount);
    if (failCalories) {
      failCalories = false;
      throw StateError('disk full');
    }
  }

  @override
  Future<void> addDayActivityMacroGoals(DateTime day, double burnedKcal) async {
    await super.addDayActivityMacroGoals(day, burnedKcal);
    if (failMacros) {
      failMacros = false;
      throw StateError('disk full');
    }
  }
}

class _FailingDelete extends DeleteUserActivityUsecase {
  bool fail = false;

  _FailingDelete(super.activities, super.config);

  @override
  Future<UserActivityEntity?> deleteUserActivity(
    UserActivityEntity activityEntity,
  ) async {
    if (fail) throw StateError('delete failed');
    return super.deleteUserActivity(activityEntity);
  }
}

class _FakeGetUser extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _FakeAddTemplate extends Fake
    implements AddCustomActivityTemplateUsecase {}

class _FakeGetTemplates extends Fake
    implements GetCustomActivityTemplatesUsecase {}

class _FakeGetKcalGoal extends Fake implements GetKcalGoalUsecase {}

class _FakeGetMacroGoal extends Fake implements GetMacroGoalUsecase {}

/// Stays in the loading state, and writes as the real bloc does: under the
/// lock, where a profile switch can drop it.
class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {
  int stored = 0;
  bool fail = false;
  bool notUndone = false;

  @override
  ActivityDetailState get state => ActivityDetailLoadingState();

  @override
  Stream<ActivityDetailState> get stream => const Stream.empty();

  @override
  Future<bool> persistActivity(
    String quantityText,
    double totalKcalBurned,
    PhysicalActivityEntity activityEntity,
    DateTime day, {
    double? sourceReportedKcal,
  }) async {
    final written = await withTrackedDayLockOnProfile(() async {
      if (fail) throw StateError('disk full');
      stored++;
      if (notUndone) throw ActivityNotUndoneException('disk full');
      return true;
    });
    return written ?? false;
  }
}
