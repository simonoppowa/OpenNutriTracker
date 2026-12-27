import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/presentation/main_screen.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/test_l10n.dart';

// #1689: food logged while the app is open has to reach the streak without an
// app restart. The real MainScreen and TrendsBloc run here; the other tabs
// stay on their loading state.

class _IdleHomeBloc extends Cubit<HomeState> implements HomeBloc {
  _IdleHomeBloc() : super(HomeLoadingState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Reports a finished reload on demand, as every path that logs, edits or
/// deletes food asks the real bloc for.
class _FakeDiaryBloc extends Cubit<DiaryState> implements DiaryBloc {
  _FakeDiaryBloc() : super(DiaryLoadingState());

  void finishReload() {
    emit(const DiaryLoadedState({}, false));
    emit(DiaryLoadingState());
  }

  @override
  DateTime currentDay = DateTime.now();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleProfileBloc extends Cubit<ProfileState> implements ProfileBloc {
  _IdleProfileBloc() : super(ProfileLoadingState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  CalendarDayState get state => CalendarDayInitial();

  @override
  void add(CalendarDayEvent event) {}
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

class _NoWeightExport extends Fake implements ExportWeightsToHealthUsecase {
  @override
  Future<void> writePending() async {}
}

class _NoWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future.value(0);
}

class _FakeConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _FakeUser extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _FakeTrackedDays extends Fake implements GetTrackedDayUsecase {
  final days = <TrackedDayEntity>[];
  int calls = 0;

  /// Holds a load open until completed.
  Completer<void>? gate;

  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async {
    calls++;
    await gate?.future;
    return days
        .where((d) => !d.day.isBefore(start) && !d.day.isAfter(end))
        .toList();
  }
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getAllEntries() async => [];
}

class _NoWeight extends Fake implements GetWeightLogUsecase {
  @override
  Future<List<WeightLogEntity>> getAllEntries() async => [];
}

void main() {
  late _FakeTrackedDays tracked;
  late _FakeDiaryBloc diaryBloc;

  setUp(() {
    tracked = _FakeTrackedDays();
    diaryBloc = _FakeDiaryBloc();
    locator
      ..registerSingleton<GetConfigUsecase>(_FakeConfig())
      ..registerSingleton<HomeBloc>(_IdleHomeBloc())
      ..registerSingleton<DiaryBloc>(diaryBloc)
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerSingleton<ActivityDetailBloc>(_FakeActivityDetailBloc())
      ..registerSingleton<ImportWorkoutsUsecase>(_NoWorkouts())
      ..registerSingleton<ExportWeightsToHealthUsecase>(_NoWeightExport())
      ..registerSingleton<ProfileBloc>(_IdleProfileBloc())
      // Lazy, so it is created inside the test's fake clock.
      ..registerLazySingleton<TrendsBloc>(
        () => TrendsBloc(
          tracked,
          _NoWeight(),
          _FakeUser(),
          _FakeConfig(),
          _NoWater(),
        ),
      );
  });

  tearDown(() async => locator.reset());

  // The idle tabs show a spinner that never ends, so nothing can settle.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpOnTrends(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: const MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: MainScreen(),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.bySemanticsIdentifier('nav-trends'));
    await settle(tester);
  }

  void setToday(double kcal) {
    final now = DateTime.now();
    tracked.days
      ..clear()
      ..add(
        TrackedDayEntity(
          day: DateTime(now.year, now.month, now.day),
          calorieGoal: 2000,
          caloriesTracked: kcal,
        ),
      );
  }

  Finder streak(int days) => find.descendant(
    of: find.ancestor(
      of: find.text(l10nEn.trendsDayStreakLabel),
      matching: find.byType(Column),
    ),
    matching: find.text('$days'),
  );

  testWidgets('food logged and deleted again while the app is open moves the '
      'streak', (tester) async {
    await pumpOnTrends(tester);
    expect(streak(0), findsWidgets);

    setToday(1900);
    diaryBloc.finishReload();
    await settle(tester);
    expect(streak(1), findsWidgets);

    setToday(0);
    diaryBloc.finishReload();
    await settle(tester);
    expect(streak(0), findsWidgets);
  });

  testWidgets('a reload keeps the picked range, and shows no spinner over the '
      'page', (tester) async {
    await pumpOnTrends(tester);
    await tester.tap(find.text('30d'));
    await settle(tester);

    setToday(1900);
    tracked.gate = Completer();
    diaryBloc.finishReload();
    await settle(tester);
    expect(locator<TrendsBloc>().state, isA<TrendsLoading>());
    expect(streak(0), findsWidgets);

    tracked.gate!.complete();
    await settle(tester);
    expect(streak(1), findsWidgets);
    final state = locator<TrendsBloc>().state as TrendsLoaded;
    expect(state.rangeDays, 30);
  });

  testWidgets('a main screen that is gone no longer reloads Trends', (
    tester,
  ) async {
    await pumpOnTrends(tester);
    await tester.pumpWidget(const SizedBox());
    final before = tracked.calls;

    diaryBloc.finishReload();
    await settle(tester);
    expect(tracked.calls, before);
  });
}
