import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/presentation/main_screen.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/quick_action/quick_action.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/log_water_dialog.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/onboarding/domain/usecase/restore_backup_usecase.dart';
import 'package:opennutritracker/features/onboarding/onboarding_screen.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/no_health_export.dart';

/// #832: where a tap on a button of the Android widget is picked up. What it
/// opens is covered by quick_action_opener_test.dart.

class _IdleHomeBloc extends Cubit<HomeState> implements HomeBloc {
  _IdleHomeBloc() : super(HomeLoadingState());

  @override
  DateTime currentDay = DateTime.now();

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

class _IdleOnboardingBloc extends Cubit<OnboardingState>
    implements OnboardingBloc {
  _IdleOnboardingBloc() : super(OnboardingLoadingState());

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

class _NoRestore extends Fake implements RestoreBackupUsecase {
  @override
  Future<bool> hasUnfinishedRestore() async => false;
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
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.opennutritracker/quick_action');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  // Asked for before the widget tap. Unanswered, it would hang the fake clock.
  const rationale = MethodChannel('com.opennutritracker/health_rationale');
  String? pending;

  setUp(() {
    pending = null;
    messenger.setMockMethodCallHandler(rationale, (_) async => false);
    messenger.setMockMethodCallHandler(channel, (_) async {
      final was = pending;
      pending = null;
      return was;
    });
    locator
      ..registerSingleton<GetConfigUsecase>(_FakeConfig())
      ..registerSingleton<HomeBloc>(_IdleHomeBloc())
      ..registerSingleton<DiaryBloc>(_IdleDiaryBloc())
      ..registerSingleton<TrendsBloc>(_IdleTrendsBloc())
      ..registerSingleton<ProfileBloc>(_IdleProfileBloc())
      ..registerSingleton<OnboardingBloc>(_IdleOnboardingBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerSingleton<ActivityDetailBloc>(_FakeActivityDetailBloc())
      ..registerSingleton<RestoreBackupUsecase>(_NoRestore())
      ..registerSingleton<ImportWorkoutsUsecase>(_NoWorkouts())
      ..registerSingleton<ExportDiaryToHealthUsecase>(NoHealthExport());
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(rationale, null);
    await locator.reset();
  });

  // The idle tabs show a spinner that never ends, so nothing can settle.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> resume(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(tester);
  }

  Future<void> pump(WidgetTester tester, String route) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          initialRoute: route,
          routes: {
            NavigationOptions.mainRoute: (_) => const MainScreen(),
            NavigationOptions.onboardingRoute: (_) => const OnboardingScreen(),
          },
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('a tap that starts the app is answered once', (tester) async {
    pending = 'water';
    await pump(tester, NavigationOptions.mainRoute);
    expect(find.byType(LogWaterDialog), findsOneWidget);

    await tester.tap(find.text('CANCEL'));
    await settle(tester);
    await resume(tester);
    expect(find.byType(LogWaterDialog), findsNothing);
  });

  testWidgets('a tap while the app is running is answered', (tester) async {
    await pump(tester, NavigationOptions.mainRoute);
    expect(find.byType(LogWaterDialog), findsNothing);

    pending = 'water';
    await resume(tester);
    expect(find.byType(LogWaterDialog), findsOneWidget);
  });

  testWidgets('a tap before or during onboarding is forgotten', (tester) async {
    pending = 'water';
    await pump(tester, NavigationOptions.onboardingRoute);
    expect(pending, isNull);

    pending = 'water';
    await resume(tester);
    expect(pending, isNull);

    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushReplacementNamed(NavigationOptions.mainRoute);
    await settle(tester);
    expect(find.byType(MainScreen), findsOneWidget);
    expect(find.byType(LogWaterDialog), findsNothing);
  });

  // Nothing compiles the two sides together, so a renamed id or an exported
  // activity would only show on a device.
  group('the Android side', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    const kotlin =
        'android/app/src/main/kotlin/com/opennutritracker/ont/opennutritracker';

    test('knows exactly the actions Dart knows', () {
      final source = File('$kotlin/QuickAction.kt').readAsStringSync();
      final ids = RegExp(
        r'^    [A-Z]+\("(\w+)"',
        multiLine: true,
      ).allMatches(source).map((m) => m.group(1));
      expect(ids, QuickAction.values.map((action) => action.name));
    });

    test('reads the button names under the keys Dart writes', () {
      final source = File('$kotlin/QuickAction.kt').readAsStringSync();
      final keys = RegExp(
        r'^    [A-Z]+\("\w+", R\.id\.\w+, "(\w+)"',
        multiLine: true,
      ).allMatches(source).map((m) => m.group(1));
      final labels = CalorieWidgetLabels.forFigures(
        lookupS(const Locale('en')),
        consumedKcal: 0,
        goalKcal: 0,
      );
      expect(keys, labels.actions.keys);
    });

    test('reads the figures under the keys Dart writes', () {
      final snapshot = const CalorieWidgetSnapshot(
        hasData: true,
        dayId: '2026-12-30',
        offsetMinutes: 0,
        consumedKcal: 1,
        goalKcal: 2,
        showsActivityTracking: false,
        macros: CalorieWidgetMacros(
          proteinIntakeG: 1,
          proteinGoalG: 2,
          carbsIntakeG: 3,
          carbsGoalG: 4,
          fatsIntakeG: 5,
          fatsGoalG: 6,
        ),
      ).toJson();
      expect(
        File('$kotlin/CalorieWidgetProvider.kt').readAsStringSync(),
        contains('optBoolean("activityTracking", true)'),
      );
      expect(snapshot['activityTracking'], isFalse);

      final macros = File('$kotlin/WidgetMacros.kt').readAsStringSync();
      final keys = RegExp(
        r'^        [A-Z]+\(\s+"(\w+)",',
        multiLine: true,
      ).allMatches(macros).map((m) => m.group(1));
      expect(keys, (snapshot['macros']! as Map<String, Object>).keys);
    });

    test('lets no other app start an action', () {
      final activity = RegExp(
        r'<activity\s[^>]*QuickActionActivity[^>]*>',
      ).firstMatch(manifest)!.group(0)!;
      expect(activity, contains('android:exported="false"'));
      // Self-closed: no intent filter to be found by.
      expect(activity, endsWith('/>'));
      // MainActivity is exported, so it must not take an action itself.
      expect(
        File('$kotlin/MainActivity.kt').readAsStringSync(),
        isNot(contains('QuickAction.of(')),
      );
    });
  });
}
