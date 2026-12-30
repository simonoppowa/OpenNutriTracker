import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/test_l10n.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import '../../helpers/fake_prepared_food_bloc.dart';

// TrendsBloc outlives a profile switch, and the page keeps its charts while
// it reloads. The new profile must not see the old one's charts meanwhile.
// The real page, bloc, coordinator and switch lock run here.

ProfileEntity _profile(String id) => ProfileEntity(
  id: id,
  name: id,
  createdAt: DateTime(2026),
  boxSuffix: '_$id',
);

/// Stands in for the open boxes: every read answers for [active]. Each
/// profile has its own streak, which tells on the page whose data it shows.
class _Boxes {
  static const streaks = {'a': 3, 'b': 5, 'c': 6};
  String active = 'a';
  Duration switchTime = const Duration(milliseconds: 50);
  bool swapping = false;

  /// Holds the reads of a profile open until completed.
  final gates = <String, Completer<void>>{};
}

class _TrackedDays extends Fake implements GetTrackedDayUsecase {
  final _Boxes boxes;
  _TrackedDays(this.boxes);

  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async {
    final profile = boxes.active;
    await boxes.gates[profile]?.future;
    final now = DateTime.now();
    return [
      for (var i = 0; i < (_Boxes.streaks[profile] ?? 0); i++)
        TrackedDayEntity(
          day: DateTime(now.year, now.month, now.day - i),
          calorieGoal: 2000,
          caloriesTracked: 1950,
        ),
    ].where((d) => !d.day.isBefore(start) && !d.day.isAfter(end)).toList();
  }
}

class _Config extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _User extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getAllEntries() async => [];
}

class _NoWeight extends Fake implements GetWeightLogUsecase {
  @override
  Future<List<WeightLogEntity>> getAllEntries() async => [];
}

/// Swaps [_Boxes.active] the way the real use case swaps the boxes.
class _Switch extends Fake implements SwitchProfileUsecase {
  final _Boxes boxes;
  _Switch(this.boxes);

  @override
  Future<void> switchProfile(ProfileEntity profile) =>
      withProfileSwitchLock(() async {
        boxes.swapping = true;
        await Future<void>.delayed(boxes.switchTime);
        boxes.active = profile.id;
        boxes.swapping = false;
      });
}

class _Profiles extends Fake implements GetProfilesUsecase {
  final _Boxes boxes;
  _Profiles(this.boxes);

  @override
  String get activeProfileId => boxes.active;
}

/// 'new' is a just-added profile, before its onboarding.
class _Users extends Fake implements UserRepository {
  final _Boxes boxes;
  _Users(this.boxes);

  @override
  Future<bool> hasUserData() async {
    // As the real boxes do.
    if (boxes.swapping) throw StateError('a profile switch is in progress');
    return boxes.active != 'new';
  }
}

class _NoWidgetStore extends Fake implements CalorieWidgetStore {
  @override
  Future<void> clear() async {}
}

class _HomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _DiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _CalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

class _ProfileBloc extends Fake implements ProfileBloc {
  @override
  void add(ProfileEvent event) {}
}

class _RecipesBloc extends Fake implements RecipesBloc {
  @override
  void add(RecipesEvent event) {}
}

class _CustomMealsBloc extends Fake implements CustomMealsBloc {
  @override
  void add(CustomMealsEvent event) {}
}

class _SettingsBloc extends Fake implements SettingsBloc {
  @override
  void add(SettingsEvent event) {}
}

void main() {
  late _Boxes boxes;
  late ProfileSwitchCoordinator coordinator;

  setUp(() {
    boxes = _Boxes();
    coordinator = ProfileSwitchCoordinator(
      _Switch(boxes),
      _Users(boxes),
      calorieWidgetStore: _NoWidgetStore(),
    );
    locator
      ..registerSingleton<PreparedFoodBloc>(FakePreparedFoodBloc())
      ..registerSingleton<GetProfilesUsecase>(_Profiles(boxes))
      ..registerSingleton<HomeBloc>(_HomeBloc())
      ..registerSingleton<DiaryBloc>(_DiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_CalendarDayBloc())
      ..registerSingleton<ProfileBloc>(_ProfileBloc())
      ..registerSingleton<RecipesBloc>(_RecipesBloc())
      ..registerSingleton<CustomMealsBloc>(_CustomMealsBloc())
      ..registerSingleton<SettingsBloc>(_SettingsBloc())
      ..registerLazySingleton<TrendsBloc>(
        () => TrendsBloc(
          _TrackedDays(boxes),
          _NoWeight(),
          _User(),
          _Config(),
          _NoWater(),
        ),
      );
  });

  tearDown(() async => locator.reset());

  final spinner = find.byType(CircularProgressIndicator);

  // The streak card shows the count above its label.
  Finder streakOf(String profile) => find.descendant(
    of: find.ancestor(
      of: find.text(l10nEn.trendsDayStreakLabel),
      matching: find.byType(Column),
    ),
    matching: find.text('${_Boxes.streaks[profile]}'),
  );

  // A spinner never settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          initialRoute: NavigationOptions.mainRoute,
          routes: {
            NavigationOptions.mainRoute: (_) =>
                const Scaffold(body: TrendsPage()),
            NavigationOptions.onboardingRoute: (_) =>
                const Scaffold(body: Text('onboarding')),
          },
        ),
      ),
    );
    await settle(tester);
    expect(streakOf('a'), findsOneWidget, reason: 'setup');
  }

  Future<void> switchTo(WidgetTester tester, String id) => coordinator.switchTo(
    tester.element(find.byType(Scaffold).last),
    _profile(id),
  );

  testWidgets('a slow load after a switch shows a spinner, never the old '
      "profile's charts", (tester) async {
    await pumpApp(tester);
    final gate = boxes.gates['b'] = Completer();

    unawaited(switchTo(tester, 'b'));
    // Frame by frame, since a flash of the old charts counts too. From the
    // first frame of the new page on.
    final oldPage = tester.state(find.byType(TrendsPage));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      for (final page in find.byType(TrendsPage).evaluate()) {
        if ((page as StatefulElement).state == oldPage) continue;
        expect(
          find.descendant(
            of: find.byElementPredicate((e) => e == page),
            matching: streakOf('a'),
          ),
          findsNothing,
          reason: 'frame $i',
        );
      }
    }
    expect(streakOf('a'), findsNothing);
    expect(spinner, findsOneWidget);

    gate.complete();
    await settle(tester);
    expect(streakOf('b'), findsOneWidget);
  });

  testWidgets('a load of the old profile that ends after the new one is '
      'dropped', (tester) async {
    await pumpApp(tester);
    final oldGate = boxes.gates['a'] = Completer();
    locator<TrendsBloc>().add(const RefreshTrendsEvent());
    await tester.pump();

    unawaited(switchTo(tester, 'b'));
    await settle(tester);
    expect(streakOf('b'), findsOneWidget);

    oldGate.complete();
    await settle(tester);
    expect(streakOf('a'), findsNothing);
    expect(streakOf('b'), findsOneWidget);
  });

  testWidgets('two quick switches end on the second profile', (tester) async {
    await pumpApp(tester);

    unawaited(switchTo(tester, 'b'));
    await tester.pump(const Duration(milliseconds: 20));
    // Long enough that the page it was asked from is gone when it is done.
    boxes.switchTime = const Duration(seconds: 1);
    unawaited(switchTo(tester, 'c'));
    await settle(tester);
    await settle(tester);

    expect(boxes.active, 'c');
    expect(streakOf('b'), findsNothing);
    expect(streakOf('c'), findsOneWidget);
  });

  testWidgets('switching away and back shows the first profile again', (
    tester,
  ) async {
    await pumpApp(tester);
    boxes.gates['b'] = Completer();

    unawaited(switchTo(tester, 'b'));
    await settle(tester);
    unawaited(switchTo(tester, 'a'));
    await settle(tester);
    expect(streakOf('a'), findsOneWidget);

    boxes.gates['b']!.complete();
    await settle(tester);
    expect(streakOf('b'), findsNothing);
    expect(streakOf('a'), findsOneWidget);
  });

  testWidgets("a failed load leaves none of the old profile's charts", (
    tester,
  ) async {
    await pumpApp(tester);
    final gate = boxes.gates['b'] = Completer();

    unawaited(switchTo(tester, 'b'));
    await settle(tester);
    gate.completeError(StateError('box is gone'));
    await settle(tester);
    expect(streakOf('a'), findsNothing);

    // The next reload, such as after logging, finds the new profile's days.
    boxes.gates.clear();
    locator<TrendsBloc>().add(const RefreshTrendsEvent());
    await settle(tester);
    expect(streakOf('b'), findsOneWidget);
  });

  testWidgets('adding a profile: its first Trends does not open on the old '
      "profile's charts, even if a load of those ended during onboarding", (
    tester,
  ) async {
    await pumpApp(tester);
    final oldGate = boxes.gates['a'] = Completer();
    locator<TrendsBloc>().add(const RefreshTrendsEvent());
    await tester.pump();

    unawaited(switchTo(tester, 'new'));
    await settle(tester);
    expect(find.text('onboarding'), findsOneWidget);
    oldGate.complete();
    await settle(tester);

    // Onboarding is done.
    final gate = boxes.gates['new'] = Completer();
    ProfileSwitchCoordinator.reloadTabBlocs();
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .pushReplacementNamed(NavigationOptions.mainRoute),
    );
    await settle(tester);
    expect(streakOf('a'), findsNothing);
    expect(spinner, findsOneWidget);

    gate.complete();
    await settle(tester);
    expect(streakOf('a'), findsNothing);
    expect(spinner, findsNothing);
  });

  testWidgets('cancelling a new profile brings the old charts back', (
    tester,
  ) async {
    await pumpApp(tester);

    unawaited(switchTo(tester, 'new'));
    await settle(tester);
    unawaited(switchTo(tester, 'a'));
    await settle(tester);

    expect(streakOf('a'), findsOneWidget);
  });

  testWidgets('a reload within one profile still keeps its charts', (
    tester,
  ) async {
    await pumpApp(tester);
    unawaited(switchTo(tester, 'b'));
    await settle(tester);

    boxes.gates['b'] = Completer();
    locator<TrendsBloc>().add(const RefreshTrendsEvent());
    await settle(tester);
    expect(locator<TrendsBloc>().state, isA<TrendsLoading>());
    expect(streakOf('b'), findsOneWidget);
    boxes.gates['b']!.complete();
    await settle(tester);
  });
}
