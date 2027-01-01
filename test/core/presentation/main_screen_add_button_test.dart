import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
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
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/weight_trend_chart.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/no_health_export.dart';
import '../../helpers/test_l10n.dart';
import '../../helpers/trends_tiles.dart';

// #531: the + button opens the same sheet on every tab; on Trends the weight
// entry leads it. The real MainScreen and TrendsBloc run here; the other
// tabs stay on their loading state.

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

  final updates = <UserEntity>[];

  @override
  Future<void> updateUser(UserEntity userEntity) async =>
      updates.add(userEntity);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  CalendarDayState get state => CalendarDayInitial();
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

class _NoWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future.value(0);
}

class _FakeConfig extends Fake implements GetConfigUsecase {
  List<String> extraMeals = const [];
  List<String>? mealOrder;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    extraMeals: extraMeals,
    mealOrder: mealOrder,
  );
}

class _FakeUser extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _NoTrackedDays extends Fake implements GetTrackedDayUsecase {
  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async => [];
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getAllEntries() async => [];
}

class _FakeWeightLog extends Fake
    implements GetWeightLogUsecase, AddWeightLogUsecase {
  final entries = <WeightLogEntity>[];

  @override
  Future<List<WeightLogEntity>> getAllEntries() async => List.of(entries);

  @override
  Future<void> addEntry(WeightLogEntity entry) async => entries.add(entry);

  @override
  Future<void> changeWeight(DateTime date, double weightKg) =>
      addEntry(WeightLogEntity(date: date, weightKg: weightKg));
}

void main() {
  late _FakeConfig config;
  late _FakeWeightLog weightLog;
  late _IdleProfileBloc profileBloc;

  setUp(() {
    config = _FakeConfig();
    weightLog = _FakeWeightLog();
    profileBloc = _IdleProfileBloc();
    locator
      ..registerSingleton<GetConfigUsecase>(config)
      ..registerSingleton<GetUserUsecase>(_FakeUser())
      ..registerSingleton<AddWeightLogUsecase>(weightLog)
      ..registerSingleton<HomeBloc>(_IdleHomeBloc())
      ..registerSingleton<DiaryBloc>(_IdleDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerSingleton<ActivityDetailBloc>(_FakeActivityDetailBloc())
      ..registerSingleton<ImportWorkoutsUsecase>(_NoWorkouts())
      ..registerSingleton<ExportDiaryToHealthUsecase>(NoHealthExport())
      ..registerSingleton<ProfileBloc>(profileBloc)
      // Lazy, so it is created inside the test's fake clock.
      ..registerLazySingleton<TrendsBloc>(
        () => TrendsBloc(
          _NoTrackedDays(),
          weightLog,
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

  Future<void> openSheetOn(WidgetTester tester, String tab) async {
    // Tall, so the Trends list builds the weight card at its end.
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: const MaterialApp(
          localizationsDelegates: [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          home: MainScreen(),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.bySemanticsIdentifier(tab));
    await settle(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await settle(tester);
  }

  Finder weightTile() => find.bySemanticsIdentifier('add-item-weight');

  for (final tab in ['nav-home', 'nav-diary', 'nav-you']) {
    testWidgets('on $tab the sheet offers food and no weight', (tester) async {
      await openSheetOn(tester, tab);
      expect(find.text(l10nEn.breakfastLabel), findsOneWidget);
      expect(find.text(l10nEn.snackLabel), findsOneWidget);
      expect(weightTile(), findsNothing);
    });
  }

  testWidgets('the sheet has the meals in the order of the settings (#1562)', (
    tester,
  ) async {
    config
      ..extraMeals = ['Second breakfast']
      ..mealOrder = ['breakfast', 'extra:second breakfast', 'lunch'];
    await openSheetOn(tester, 'nav-home');

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(
      [l10nEn.breakfastLabel, 'Second breakfast', l10nEn.lunchLabel].map(top),
      isSorted<num>(),
    );
  });

  testWidgets('on Trends the weight leads the sheet, food stays below', (
    tester,
  ) async {
    await openSheetOn(tester, 'nav-trends');
    expect(weightTile(), findsOneWidget);
    for (final label in [
      l10nEn.activityLabel,
      l10nEn.breakfastLabel,
      l10nEn.lunchLabel,
      l10nEn.dinnerLabel,
      l10nEn.snackLabel,
      l10nEn.recipesLabel,
    ]) {
      expect(
        tester.getTopLeft(find.text(label)).dy,
        greaterThan(tester.getBottomLeft(weightTile()).dy),
        reason: label,
      );
    }
  });

  testWidgets('a weight saved from the sheet is in the chart at once and the '
      'range stays', (tester) async {
    await openSheetOn(tester, 'nav-trends');
    locator<TrendsBloc>().add(const LoadTrendsEvent(rangeDays: 30));
    await settle(tester);
    Finder onTile(String text) =>
        find.descendant(of: trendsTile('weight'), matching: find.text(text));
    expect(onTile('–'), findsOneWidget);

    await tester.tap(weightTile());
    await settle(tester);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(SetWeightDialog), findsOneWidget);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await settle(tester);

    expect(weightLog.entries, hasLength(1));
    expect(profileBloc.updates, hasLength(1));
    expect(onTile('–'), findsNothing);
    await tester.ensureVisible(trendsTile('weight'));
    await settle(tester);
    await tester.tap(trendsTile('weight'));
    await settle(tester);
    final chart = tester.widget<WeightTrendChart>(
      find.byType(WeightTrendChart),
    );
    expect(chart.entries, weightLog.entries);
    expect(chart.windowDays, 30);
  });

  testWidgets('cancelling the weight entry saves nothing', (tester) async {
    await openSheetOn(tester, 'nav-trends');
    await tester.tap(weightTile());
    await settle(tester);
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await settle(tester);

    expect(find.byType(SetWeightDialog), findsNothing);
    expect(weightLog.entries, isEmpty);
    expect(profileBloc.updates, isEmpty);
  });
}
