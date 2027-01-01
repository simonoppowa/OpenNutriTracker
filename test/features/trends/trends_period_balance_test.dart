import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/logged_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_logged_days_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/period_balance_card.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/test_l10n.dart';
import '../../helpers/trends_tiles.dart';

// #1507: the Trends page runs the real bloc over fake reads, so these cover
// the wiring from the logged days to the figures on the card.

class _FakeTrackedDays extends Fake implements GetTrackedDayUsecase {
  List<TrackedDayEntity> rows = [];

  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async => [
    for (final row in rows)
      if (!row.day.isBefore(start) && !row.day.isAfter(end)) row,
  ];
}

class _FakeLoggedDays extends Fake implements GetLoggedDaysUsecase {
  Map<String, LoggedDayEntity> days = {};
  bool throws = false;
  final offsets = <int>[];

  @override
  Future<Map<String, LoggedDayEntity>> getLoggedDays(int offset) async {
    offsets.add(offset);
    if (throws) throw Exception('boom');
    return days;
  }
}

class _FakeWeightLog extends Fake implements GetWeightLogUsecase {
  @override
  Future<List<WeightLogEntity>> getAllEntries() async => [];
}

class _FakeWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getAllEntries() async => [];
}

class _FakeUser extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async => UserEntity(
    birthday: DateTime(1990),
    heightCM: 175,
    weightKG: 75,
    gender: UserGenderEntity.female,
    goal: UserWeightGoalEntity.maintainWeight,
    pal: UserPALEntity.active,
  );
}

class _FakeConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async => const ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    dayStartOffsetHours: 4,
    dayStartOffsetMinutes: 30,
  );
}

const _complete = LoggedDayEntity(
  entries: 2,
  withEnergy: 2,
  withCarbs: 2,
  withFat: 2,
  withProtein: 2,
);

// Pinned: with the 04:30 day start below, the hours after midnight still
// belong to the day before.
final _now = DateTime(2026, 9, 15, 12);

DateTime _daysAgo(int days) => DateTime(_now.year, _now.month, _now.day - days);

String _key(DateTime day) {
  String two(int value) => '$value'.padLeft(2, '0');
  return '${day.year}-${two(day.month)}-${two(day.day)}';
}

TrackedDayEntity _row(
  int daysAgo, {
  required double kcal,
  required double kcalGoal,
  double protein = 80,
}) => TrackedDayEntity(
  day: _daysAgo(daysAgo),
  calorieGoal: kcalGoal,
  caloriesTracked: kcal,
  carbsGoal: 250,
  carbsTracked: 260,
  fatGoal: 70,
  fatTracked: 70,
  proteinGoal: 90,
  proteinTracked: protein,
);

void main() {
  late _FakeTrackedDays tracked;
  late _FakeLoggedDays logged;

  setUp(() {
    DayBoundaryCalc.clock = () => _now;
    tracked = _FakeTrackedDays();
    logged = _FakeLoggedDays();
  });

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await locator.reset();
  });

  TrendsBloc register({bool withLoggedDays = true}) {
    final bloc = TrendsBloc(
      tracked,
      _FakeWeightLog(),
      _FakeUser(),
      _FakeConfig(),
      _FakeWater(),
      getLoggedDaysUsecase: withLoggedDays ? logged : null,
    );
    locator.registerSingleton<TrendsBloc>(bloc);
    return bloc;
  }

  Future<void> pump(WidgetTester tester, {bool kilojoules = false}) async {
    tester.view.physicalSize = const Size(400, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: kilojoules),
        child: MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: TrendsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openTrendsTile(tester, 'calories');
  }

  Finder inCard(Finder matching) =>
      find.descendant(of: find.byType(PeriodBalanceCard), matching: matching);

  /// Two logged days and one with a goal but nothing logged.
  void seedTwoOfThree() {
    tracked.rows = [
      _row(3, kcal: 2850, kcalGoal: 2900),
      _row(2, kcal: 1600, kcalGoal: 2000),
      _row(1, kcal: 0, kcalGoal: 2000),
    ];
    logged.days = {_key(_daysAgo(3)): _complete, _key(_daysAgo(2)): _complete};
  }

  testWidgets('sums intake and goal over the logged days only', (tester) async {
    seedTwoOfThree();
    register();
    await pump(tester);

    expect(
      inCard(find.text('4,450 / 4,900 kcal · 450 kcal under goal')),
      findsOneWidget,
    );
    expect(inCard(find.text('520 / 500 g · 20 g over goal')), findsOneWidget);
    // Exactly on goal: nothing to add.
    expect(inCard(find.text('140 / 140 g')), findsOneWidget);
    expect(
      inCard(find.text(l10nEn.trendsPeriodDaysCounted(2, 7))),
      findsOneWidget,
    );
    expect(inCard(find.text(l10nEn.trendsPeriodTodayIncluded)), findsNothing);
  });

  testWidgets('kJ: energy converts, grams do not', (tester) async {
    seedTwoOfThree();
    register();
    await pump(tester, kilojoules: true);

    // 4450 and 4900 kcal; the difference is between the two shown figures.
    expect(
      inCard(find.text('18,619 / 20,502 kJ · 1,883 kJ under goal')),
      findsOneWidget,
    );
    expect(inCard(find.text('520 / 500 g · 20 g over goal')), findsOneWidget);
  });

  testWidgets('says that today is included once it has an entry', (
    tester,
  ) async {
    tracked.rows = [_row(0, kcal: 300, kcalGoal: 2000)];
    logged.days = {_key(_daysAgo(0)): _complete};
    register();
    await pump(tester);

    expect(inCard(find.text(l10nEn.trendsPeriodTodayIncluded)), findsOneWidget);
  });

  testWidgets('before the day starts, the window ends on the day before', (
    tester,
  ) async {
    // 02:00 on the 15th is still the 14th, so the week is the 8th to the 14th.
    DayBoundaryCalc.clock = () => DateTime(2026, 9, 15, 2);
    tracked.rows = [
      _row(1, kcal: 300, kcalGoal: 2000),
      _row(7, kcal: 1900, kcalGoal: 2100),
    ];
    logged.days = {_key(_daysAgo(1)): _complete, _key(_daysAgo(7)): _complete};
    register();
    await pump(tester);

    expect(
      inCard(find.text('2,200 / 4,100 kcal · 1,900 kcal under goal')),
      findsOneWidget,
    );
    expect(
      inCard(find.text(l10nEn.trendsPeriodDaysCounted(2, 7))),
      findsOneWidget,
    );
    expect(inCard(find.text(l10nEn.trendsPeriodTodayIncluded)), findsOneWidget);
  });

  testWidgets('nothing logged shows no figures', (tester) async {
    tracked.rows = [_row(1, kcal: 0, kcalGoal: 2000)];
    register();
    await pump(tester);

    expect(inCard(find.text(l10nEn.trendsPeriodNothingLogged)), findsOneWidget);
    expect(inCard(find.byType(LinearProgressIndicator)), findsNothing);
  });

  testWidgets('no data, a measured zero and a partial total read differently', (
    tester,
  ) async {
    tracked.rows = [
      TrackedDayEntity(
        day: _daysAgo(2),
        calorieGoal: 2000,
        caloriesTracked: 0,
        carbsGoal: 250,
        carbsTracked: 0,
        fatGoal: 70,
        fatTracked: 0,
        proteinGoal: 90,
        proteinTracked: 0,
      ),
      _row(1, kcal: 500, kcalGoal: 2000),
    ];
    logged.days = {
      // Measured at 0 kcal; no protein or fat value; carbs known for one.
      _key(_daysAgo(2)): const LoggedDayEntity(
        entries: 2,
        withEnergy: 2,
        withCarbs: 1,
        withFat: 0,
        withProtein: 0,
      ),
      _key(_daysAgo(1)): const LoggedDayEntity(
        entries: 1,
        withEnergy: 1,
        withCarbs: 1,
        withFat: 1,
        withProtein: 0,
      ),
    };
    register();
    await pump(tester);

    // The zero day counts with its goal.
    expect(
      inCard(find.text('500 / 4,000 kcal · 3,500 kcal under goal')),
      findsOneWidget,
    );
    // Fat has a value on one day only.
    expect(inCard(find.text('70 / 70 g')), findsOneWidget);
    expect(
      inCard(find.text(l10nEn.trendsPeriodBasedOnDays(1))),
      findsOneWidget,
    );
    // Protein has none at all.
    expect(inCard(find.text(l10nEn.notAvailableLabel)), findsOneWidget);
    // Only carbs miss a value on a counted day, so only their row says so.
    final note = inCard(find.text(l10nEn.trendsPeriodIncompleteNote));
    expect(note, findsOneWidget);
    expect(
      tester.getTopLeft(note).dy,
      inInclusiveRange(
        tester.getTopLeft(inCard(find.text(l10nEn.carbsLabel))).dy,
        tester.getTopLeft(inCard(find.text(l10nEn.fatLabel))).dy,
      ),
    );
  });

  for (final kilojoules in [false, true]) {
    testWidgets('fits a 320 dp phone at 2x text with seven-digit sums '
        '(${kilojoules ? 'kJ' : 'kcal'})', (tester) async {
      tester.view.physicalSize = const Size(320, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // The card on its own: the rest of the page is not under test here.
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => EnergyUnitProvider(usesKilojoules: kilojoules),
          child: MaterialApp(
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: PeriodBalanceCard(
                    days: [_row(1, kcal: 1606000, kcalGoal: 1650000)],
                    loggedDays: {_key(_daysAgo(1)): _complete},
                    windowDays: 7,
                    today: _now,
                    palette: AppPalette.light,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining(' over goal'), findsOneWidget);
    });
  }

  testWidgets('a refresh re-reads the logged days', (tester) async {
    seedTwoOfThree();
    final bloc = register();
    await pump(tester);

    // What a profile switch or a deleted entry leaves behind.
    tracked.rows = [];
    logged.days = {};
    bloc.add(const RefreshTrendsEvent());
    await tester.pumpAndSettle();

    expect(inCard(find.text(l10nEn.trendsPeriodNothingLogged)), findsOneWidget);
  });

  test('the bloc asks for the days at the configured day start', () async {
    final bloc = register()..add(const LoadTrendsEvent());
    await bloc.stream.firstWhere((state) => state is TrendsLoaded);

    expect(logged.offsets, [4 * 60 + 30]);
  });

  test('a failed read fails the load, and the next refresh recovers', () async {
    logged.throws = true;
    final bloc = register()..add(const LoadTrendsEvent());

    expect(
      await bloc.stream.firstWhere((state) => state is! TrendsLoading),
      isA<TrendsFailed>(),
    );

    // The next refresh reads again and recovers.
    seedTwoOfThree();
    logged.throws = false;
    bloc.add(const RefreshTrendsEvent());
    final loaded =
        await bloc.stream.firstWhere((state) => state is! TrendsLoading)
            as TrendsLoaded;
    expect(loaded.loggedDays, logged.days);
  });

  testWidgets('without the logged days the card is left out', (tester) async {
    seedTwoOfThree();
    register(withLoggedDays: false);
    await pump(tester);

    expect(find.byType(PeriodBalanceCard), findsNothing);
  });
}
