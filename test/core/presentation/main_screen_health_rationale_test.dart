import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/presentation/main_screen.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

// Health Connect's "privacy policy" link reaches the running app, because
// MainActivity is singleTask. The user usually comes from the health-sync
// screen, which is then already what the link asks for.

class _IdleHomeBloc extends Cubit<HomeState> implements HomeBloc {
  _IdleHomeBloc() : super(HomeLoadingState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleDiaryBloc extends Cubit<DiaryState> implements DiaryBloc {
  _IdleDiaryBloc() : super(DiaryLoadingState());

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

class _IdleTrendsBloc extends Cubit<TrendsState> implements TrendsBloc {
  _IdleTrendsBloc() : super(TrendsLoading());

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

void main() {
  const channel = MethodChannel('com.opennutritracker/health_rationale');
  final navigator = GlobalKey<NavigatorState>();
  late bool pending;

  setUp(() {
    pending = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async {
          final answer = pending;
          pending = false;
          return answer;
        });
    locator
      ..registerSingleton<GetConfigUsecase>(_FakeConfig())
      ..registerSingleton<HomeBloc>(_IdleHomeBloc())
      ..registerSingleton<DiaryBloc>(_IdleDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerSingleton<ActivityDetailBloc>(_FakeActivityDetailBloc())
      ..registerSingleton<ImportWorkoutsUsecase>(_NoWorkouts())
      ..registerSingleton<ExportWeightsToHealthUsecase>(_NoWeightExport())
      ..registerSingleton<ProfileBloc>(_IdleProfileBloc())
      ..registerSingleton<TrendsBloc>(_IdleTrendsBloc());
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await locator.reset();
  });

  // The idle tabs show a spinner that never ends, so nothing can settle.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: MaterialApp(
          navigatorKey: navigator,
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const MainScreen(),
          routes: {
            NavigationOptions.healthSyncRoute: (_) =>
                const Scaffold(body: Text('health sync')),
          },
        ),
      ),
    );
    await settle(tester);
  }

  /// What the running app sees when an intent brings it back.
  Future<void> returnToApp(WidgetTester tester) async {
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
  }

  final healthSync = find.text('health sync', skipOffstage: false);

  testWidgets('a request opens the health-sync screen', (tester) async {
    await pumpApp(tester);

    pending = true;
    await returnToApp(tester);

    expect(healthSync, findsOneWidget);
  });

  testWidgets('a request does not stack a second health-sync screen', (
    tester,
  ) async {
    await pumpApp(tester);
    navigator.currentState!.pushNamed(NavigationOptions.healthSyncRoute);
    await settle(tester);

    pending = true;
    await returnToApp(tester);
    expect(healthSync, findsOneWidget);

    navigator.currentState!.pop();
    await settle(tester);
    expect(healthSync, findsNothing);
  });

  testWidgets('a request opens the screen over any other one', (tester) async {
    await pumpApp(tester);
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Text('other')),
    );
    await settle(tester);

    pending = true;
    await returnToApp(tester);

    expect(healthSync, findsOneWidget);
  });

  testWidgets('returning without a request opens nothing', (tester) async {
    await pumpApp(tester);
    await returnToApp(tester);

    expect(healthSync, findsNothing);
  });
}
