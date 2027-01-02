import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:opennutritracker/core/data/data_source/health/health_active_energy_reader.dart';
import 'package:opennutritracker/core/data/data_source/health/health_package_service.dart';
import 'package:opennutritracker/core/domain/usecase/refresh_active_energy_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/day_screens.dart';
import '../../helpers/fake_reload_blocs.dart';

/// Home loads at the start, on a resume, after a profile switch and after
/// every change, so that is when the active energy is read (#1756).
void main() {
  late _Refresh refresh;
  late _HomeBloc home;
  late ReloadRecorder reloads;

  tearDown(locator.reset);

  Future<void> open(WidgetTester tester, {bool registered = true}) async {
    // For everything Home needs besides the blocs below.
    await pumpDayScreen(tester, DayScreen.home);
    final loaded = locator<HomeBloc>().state as HomeLoadedState;
    await tester.pumpWidget(const SizedBox());
    for (final unregister in [
      locator.unregister<HomeBloc>,
      locator.unregister<DiaryBloc>,
      locator.unregister<CalendarDayBloc>,
    ]) {
      await unregister();
    }
    home = _HomeBloc(loaded);
    reloads = ReloadRecorder()..register();
    locator.registerSingleton<HomeBloc>(home);
    refresh = _Refresh();
    if (registered) {
      locator.registerSingleton<RefreshActiveEnergyUsecase>(refresh);
    }
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: const MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(body: HomePage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('reads once Home has loaded', (tester) async {
    await open(tester);
    expect(refresh.calls, 1);
    expect(home.loads, 1);
    expect(reloads.log, isEmpty);
  });

  testWidgets('reads again on a resume', (tester) async {
    await open(tester);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(refresh.calls, 2);
  });

  testWidgets('reads when Home had loaded before its page was there, as '
      'after a profile switch', (tester) async {
    await open(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: const MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          home: Scaffold(body: HomePage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(refresh.calls, 2);
  });

  testWidgets('a new goal reloads Home and the Diary, and that reload does '
      'not read again', (tester) async {
    await open(tester);
    refresh.answers = Completer();
    home.add(const LoadItemsEvent());
    await tester.pumpAndSettle();
    expect((refresh.calls, home.loads), (2, 2));

    // Energy grows with every step: each read may bring a new goal.
    refresh.always = true;
    refresh.answers!.complete(true);
    await tester.pumpAndSettle();
    expect((refresh.calls, home.loads), (2, 3));
    expect(reloads.log, [
      'LoadDiaryYearEvent',
      'RefreshCalendarDayEvent',
      'RefreshTrendsEvent',
    ]);

    // The next load of anybody else's reads again.
    home.add(const LoadItemsEvent());
    await tester.pumpAndSettle();
    expect(refresh.calls, 3);
  });

  testWidgets('a read that ends when Home is gone does nothing', (
    tester,
  ) async {
    await open(tester);
    refresh.answers = Completer();
    home.add(const LoadItemsEvent());
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    refresh.answers!.complete(true);
    await tester.pumpAndSettle();
    expect(home.loads, 2);
  });

  testWidgets('without it, as on Android, Home just loads', (tester) async {
    await open(tester, registered: false);
    expect(home.loads, 1);
    expect(tester.takeException(), isNull);
  });

  test('is there on iOS only', () async {
    registerActiveEnergyGoal(
      HealthActiveEnergyReader(
        Health(),
        platform: HealthTargetPlatform.android,
      ),
    );
    expect(locator.isRegistered<RefreshActiveEnergyUsecase>(), isFalse);

    registerActiveEnergyGoal(
      HealthActiveEnergyReader(Health(), platform: HealthTargetPlatform.ios),
    );
    expect(locator.isRegistered<RefreshActiveEnergyUsecase>(), isTrue);
  });
}

class _Refresh extends Fake implements RefreshActiveEnergyUsecase {
  int calls = 0;
  bool always = false;
  Completer<bool>? answers;

  @override
  Future<bool> refresh() {
    calls++;
    return answers?.future ?? Future.value(always);
  }
}

/// Answers each load with [_loaded], a moment later.
class _HomeBloc extends Fake implements HomeBloc {
  _HomeBloc(this._loaded);

  final HomeLoadedState _loaded;
  final _states = StreamController<HomeState>.broadcast();
  int loads = 0;

  @override
  HomeState state = HomeInitial();

  @override
  DateTime currentDay = DateTime(2026, 10, 14);

  @override
  bool get showsActiveProfile => true;

  @override
  Stream<HomeState> get stream => _states.stream;

  @override
  void add(HomeEvent event) {
    loads++;
    _states.add(state = HomeLoadingState());
    scheduleMicrotask(() => _states.add(state = _loaded));
  }
}
