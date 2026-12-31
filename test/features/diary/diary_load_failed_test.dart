import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/day_info_widget.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_table_calendar.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/page_load_harness.dart';

// When the Diary could not read its data it kept its progress circle for
// good: the page when the calendar failed, the space below the calendar when
// the day did. The real blocs and page run here over sources that fail on
// demand.

final _today = DateTime(2026, 10, 11);
final _picked = DateTime.utc(2026, 10, 3);

/// The settings the day view reads, which never fail: [_Activities] does.
class _Config extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _LateBoundary extends Fake with LoadGate implements GetConfigUsecase {
  int dayStartOffsetHours = 22;

  @override
  Future<ConfigEntity> getConfig() async {
    await pass();
    return ConfigEntity(
      true,
      true,
      false,
      AppThemeEntity.system,
      dayStartOffsetHours: dayStartOffsetHours,
    );
  }
}

/// Read once per load of the day view.
class _Activities extends Fake with LoadGate implements GetUserActivityUsecase {
  @override
  Future<List<UserActivityEntity>> getUserActivityByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    await pass();
    return [];
  }
}

/// Its [goal] tells one load, or one profile, from the next on screen. Read
/// by the calendar after the settings, through the gate.
class _TrackedDays extends Fake with LoadGate implements GetTrackedDayUsecase {
  double goal = 2000;

  TrackedDayEntity _row(DateTime day) =>
      TrackedDayEntity(day: day, calorieGoal: goal, caloriesTracked: 100);

  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async {
    await pass();
    return [_row(_today)];
  }

  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async => _row(day);
}

class _NoIntakes extends Fake implements GetIntakeUsecase {
  @override
  Future<Set<String>> getDayKeysWithIntakes(int offsetTotalMinutes) async => {};

  @override
  Future<List<IntakeEntity>> getBreakfastIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];

  @override
  Future<List<IntakeEntity>> getLunchIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];

  @override
  Future<List<IntakeEntity>> getDinnerIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];

  @override
  Future<List<IntakeEntity>> getSnackIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];

  @override
  Future<List<IntakeEntity>> getExtraMealIntakesByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];
}

class _User extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _Home extends Fake implements HomeBloc {}

class _MealDetail extends Fake implements MealDetailBloc {}

class _ActivityDetail extends Fake implements ActivityDetailBloc {}

class _DeleteIntake extends Fake implements DeleteIntakeUsecase {}

class _DeleteActivity extends Fake implements DeleteUserActivityUsecase {}

class _AddTrackedDay extends Fake implements AddTrackedDayUsecase {}

class _UpdateIntake extends Fake implements UpdateIntakeUsecase {}

class _UpdateActivity extends Fake implements UpdateUserActivityUsecase {}

class _AddConfig extends Fake implements AddConfigUsecase {}

void main() {
  const retry = 'diary-retry';
  const dayRetry = 'diary-day-retry';
  late LoadGate calendarLoads;
  late _Activities dayLoads;
  late _TrackedDays trackedDays;
  late ValueNotifier<DateTime?> pickedDay;

  void setUpDiary(GetConfigUsecase calendarConfig) {
    calendarLoads = calendarConfig as LoadGate;
    dayLoads = _Activities();
    trackedDays = _TrackedDays();
    pickedDay = ValueNotifier(null);
    // Lazy, so they are created inside the test's fake clock.
    locator
      ..registerLazySingleton<DiaryBloc>(
        () => DiaryBloc(trackedDays, calendarConfig, _NoIntakes()),
      )
      ..registerLazySingleton<CalendarDayBloc>(
        () => CalendarDayBloc(
          dayLoads,
          _NoIntakes(),
          _DeleteIntake(),
          _DeleteActivity(),
          trackedDays,
          _AddTrackedDay(),
          _UpdateIntake(),
          _UpdateActivity(),
          _Config(),
          _AddConfig(),
        ),
      )
      ..registerSingleton<GetConfigUsecase>(_Config())
      ..registerSingleton<GetIntakeUsecase>(_NoIntakes())
      ..registerSingleton<GetUserUsecase>(_User())
      ..registerSingleton<HomeBloc>(_Home())
      ..registerSingleton<MealDetailBloc>(_MealDetail())
      ..registerSingleton<ActivityDetailBloc>(_ActivityDetail());
  }

  setUp(() {
    DayBoundaryCalc.clock = () => DateTime(2026, 10, 11, 20, 40);
    setUpDiary(GatedConfig());
  });

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await locator.reset();
  });

  // The main screen keeps the picked day, for its + button.
  Widget diary([Key? key]) => DiaryPage(key: key, pickedDay: pickedDay);

  Future<void> reload(WidgetTester tester) async {
    // What every logged, changed or deleted entry sends.
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(const RefreshCalendarDayEvent());
    await settleLoad(tester);
  }

  final calendar = find.byType(DiaryTableCalendar);
  final day = find.byType(DayInfoWidget);

  Future<void> pick(WidgetTester tester, DateTime date) async {
    tester.widget<DiaryTableCalendar>(calendar).onDateSelected(date, const {});
    await settleLoad(tester);
  }

  void expectDiary(WidgetTester tester, DateTime date, {double goal = 2000}) {
    expect(find.byType(ErrorDialog), findsNothing);
    expect(loadSpinner, findsNothing);
    final marks = tester.widget<DiaryTableCalendar>(calendar);
    expect(DateUtils.isSameDay(marks.selectedDate, date), isTrue);
    expect(marks.trackedDaysMap.values.single.calorieGoal, goal);
    final shown = tester.widget<DayInfoWidget>(day);
    expect(DateUtils.isSameDay(shown.selectedDay, date), isTrue);
    expect(DateUtils.isSameDay(shown.trackedDayEntity!.day, date), isTrue);
    expect(shown.trackedDayEntity!.calorieGoal, goal);
  }

  group('the calendar', () {
    testWidgets('a failing first load shows the error and logs it once', (
      tester,
    ) async {
      final errors = recordErrors();
      calendarLoads.fails = true;
      await pumpLoadingPage(tester, diary());

      expectLoadError(retry);
      expect(errors, hasLength(1));
      expect(errors.single.error, isA<StateError>());
      expect(errors.single.stackTrace, isNotNull);
    });

    testWidgets('Retry shows progress, then the Diary once the data can be '
        'read', (tester) async {
      calendarLoads
        ..fails = true
        ..gates.addAll([Completer()..complete(), Completer()]);
      await pumpLoadingPage(tester, diary());

      calendarLoads.fails = false;
      await tester.tap(retryButton(retry));
      await settleLoad(tester);
      expect(loadSpinner, findsOneWidget);
      expect(find.byType(ErrorDialog), findsNothing);

      calendarLoads.gates.last.complete();
      await settleLoad(tester);
      expectDiary(tester, _today);
    });

    testWidgets('a Retry that fails again shows the error again, and the '
        'next one still works', (tester) async {
      calendarLoads.fails = true;
      await pumpLoadingPage(tester, diary());

      await tester.tap(retryButton(retry));
      await settleLoad(tester);
      expect(calendarLoads.loads, 2);
      expectLoadError(retry);

      calendarLoads.fails = false;
      await tester.tap(retryButton(retry));
      await settleLoad(tester);
      expectDiary(tester, _today);
    });

    testWidgets('a Retry after a failed first load opens the logical today, '
        'as a first load does', (tester) async {
      await locator.reset();
      // Under a 22:00 day start, 20:40 on the 11th still belongs to the 10th.
      setUpDiary(_LateBoundary());
      calendarLoads.fails = true;
      await pumpLoadingPage(tester, diary());

      calendarLoads.fails = false;
      await tester.tap(retryButton(retry));
      await settleLoad(tester);
      expect(pickedDay.value, isNull);
      expect(
        DateUtils.isSameDay(
          tester.widget<DayInfoWidget>(day).trackedDayEntity!.day,
          DateTime(2026, 10, 10),
        ),
        isTrue,
      );
    });

    testWidgets('a failing refresh replaces the old Diary but names the '
        'picked day, which the + button still logs to', (tester) async {
      await pumpLoadingPage(tester, diary());
      await pick(tester, _picked);
      expectDiary(tester, _picked);

      calendarLoads.fails = true;
      dayLoads.fails = true;
      await reload(tester);
      expectLoadError(retry);
      expect(calendar, findsNothing);
      expect(day, findsNothing);
      expect(pickedDay.value, _picked);
      expect(find.text('Saturday, October 3, 2026'), findsOneWidget);

      // One Retry brings back both parts, still on that day.
      calendarLoads.fails = false;
      dayLoads.fails = false;
      trackedDays.goal = 1800;
      await tester.tap(retryButton(retry));
      await settleLoad(tester);
      expectDiary(tester, _picked, goal: 1800);
    });

    testWidgets('on today the error names no day, and the next reload brings '
        'the Diary back by itself', (tester) async {
      await pumpLoadingPage(tester, diary());
      calendarLoads.fails = true;
      await reload(tester);
      expectLoadError(retry);
      expect(find.textContaining('2026'), findsNothing);

      calendarLoads.fails = false;
      await reload(tester);
      expectDiary(tester, _today);
    });

    for (final fails in [false, true]) {
      testWidgets('an old load that ${fails ? 'fails' : 'succeeds'} late does '
          'not replace the newer calendar', (tester) async {
        calendarLoads.gates.add(Completer());
        await pumpLoadingPage(tester, diary());
        await reload(tester);
        expectDiary(tester, _today);

        calendarLoads.fails = fails;
        trackedDays.goal = 1500;
        calendarLoads.gates.single.complete();
        await settleLoad(tester);
        expectDiary(tester, _today);
      });
    }

    testWidgets('an old load past its settings does not replace the newer '
        'calendar', (tester) async {
      trackedDays.gates.add(Completer());
      await pumpLoadingPage(tester, diary());
      await reload(tester);
      expectDiary(tester, _today);

      trackedDays.goal = 1500;
      trackedDays.gates.single.complete();
      await settleLoad(tester);
      expectDiary(tester, _today);
    });

    testWidgets('an old load with the previous profile\'s day start does not '
        'move today', (tester) async {
      await locator.reset();
      final config = _LateBoundary()..gates.add(Completer());
      setUpDiary(config);
      await pumpLoadingPage(tester, diary());
      config.dayStartOffsetHours = 0;
      await reload(tester);
      expectDiary(tester, _today);

      config.dayStartOffsetHours = 22;
      config.gates.single.complete();
      await settleLoad(tester);
      expect(locator<DiaryBloc>().currentDay, _today);
    });

    testWidgets('an old load that succeeds late does not hide a newer error', (
      tester,
    ) async {
      calendarLoads.gates.addAll([Completer(), Completer()]);
      await pumpLoadingPage(tester, diary());
      await reload(tester);

      calendarLoads.fails = true;
      calendarLoads.gates[1].complete();
      await settleLoad(tester);
      expectLoadError(retry);

      calendarLoads.fails = false;
      calendarLoads.gates[0].complete();
      await settleLoad(tester);
      expectLoadError(retry);
    });

    testWidgets('after a profile switch a failed load shows nothing of the '
        'previous profile', (tester) async {
      await pumpLoadingPage(tester, diary(const ValueKey('first')));
      await pick(tester, _picked);

      // The switch reloads the blocs, which stay, and replaces the main
      // screen with its picked day.
      calendarLoads.fails = true;
      dayLoads.fails = true;
      locator<DiaryBloc>().add(const LoadDiaryYearEvent());
      locator<CalendarDayBloc>().add(const RefreshCalendarDayEvent());
      pickedDay = ValueNotifier(null);
      await pumpLoadingPage(tester, diary(const ValueKey('second')));
      expectLoadError(retry);
      expect(find.textContaining('2026'), findsNothing);

      calendarLoads.fails = false;
      dayLoads.fails = false;
      trackedDays.goal = 1700;
      await tester.tap(retryButton(retry));
      await settleLoad(tester);
      expectDiary(tester, _today, goal: 1700);
    });

    testWidgets('at 320 px and the largest text Retry stays in reach', (
      tester,
    ) async {
      pickedDay.value = _picked;
      calendarLoads
        ..fails = true
        ..gates.addAll([Completer()..complete(), Completer()]);
      await pumpLoadingPage(
        tester,
        diary(),
        size: const Size(320, 480),
        textScale: 3.2,
      );
      expect(find.text('Saturday, October 3, 2026'), findsOneWidget);
      await expectRetryReachable(tester, retry);
      await settleLoad(tester);
      expect(calendarLoads.loads, 2);
    });
  });

  group('the day below the calendar', () {
    testWidgets('a failing load shows the error there and logs it once, and '
        'the calendar stays', (tester) async {
      final errors = recordErrors();
      dayLoads.fails = true;
      await pumpLoadingPage(tester, diary());

      expectLoadError(dayRetry);
      expect(calendar, findsOneWidget);
      expect(day, findsNothing);
      expect(errors, hasLength(1));
      expect(errors.single.error, isA<StateError>());
    });

    testWidgets('Retry shows progress, fails again, and then works', (
      tester,
    ) async {
      dayLoads
        ..fails = true
        ..gates.addAll([Completer()..complete(), Completer()]);
      await pumpLoadingPage(tester, diary());

      await tester.tap(retryButton(dayRetry));
      await settleLoad(tester);
      expect(loadSpinner, findsOneWidget);
      expect(find.byType(ErrorDialog), findsNothing);
      dayLoads.gates.last.complete();
      await settleLoad(tester);
      expectLoadError(dayRetry);

      dayLoads.fails = false;
      await tester.tap(retryButton(dayRetry));
      await settleLoad(tester);
      expect(dayLoads.loads, 3);
      expectDiary(tester, _today);
    });

    testWidgets('a failing refresh replaces the old day, and picking another '
        'day still works', (tester) async {
      await pumpLoadingPage(tester, diary());
      dayLoads.fails = true;
      await reload(tester);
      expectLoadError(dayRetry);
      expect(day, findsNothing);

      dayLoads.fails = false;
      await pick(tester, _picked);
      expectDiary(tester, _picked);
    });

    testWidgets('an old load of the same day does not replace the newer one, '
        'nor a newer error', (tester) async {
      dayLoads.gates.addAll([Completer(), Completer()]);
      await pumpLoadingPage(tester, diary());
      locator<CalendarDayBloc>().add(const RefreshCalendarDayEvent());
      await settleLoad(tester);
      await reload(tester);
      expectDiary(tester, _today);

      trackedDays.goal = 1500;
      dayLoads.gates[0].complete();
      await settleLoad(tester);
      expect(
        tester.widget<DayInfoWidget>(day).trackedDayEntity!.calorieGoal,
        2000,
      );

      dayLoads.fails = true;
      await reload(tester);
      expectLoadError(dayRetry);
      dayLoads.fails = false;
      dayLoads.gates[1].complete();
      await settleLoad(tester);
      expectLoadError(dayRetry);
    });

    testWidgets('an old load of another day that fails late does not replace '
        'the picked day', (tester) async {
      dayLoads.gates.add(Completer());
      await pumpLoadingPage(tester, diary());
      await pick(tester, _picked);
      expectDiary(tester, _picked);

      dayLoads.fails = true;
      dayLoads.gates.single.complete();
      await settleLoad(tester);
      expectDiary(tester, _picked);
    });

    testWidgets('at 320 px and the largest text Retry stays in reach', (
      tester,
    ) async {
      dayLoads
        ..fails = true
        ..gates.addAll([Completer()..complete(), Completer()]);
      await pumpLoadingPage(
        tester,
        diary(),
        size: const Size(320, 480),
        textScale: 3.2,
      );
      await expectRetryReachable(tester, dayRetry);
      await settleLoad(tester);
      expect(dayLoads.loads, 2);
    });
  });
}
