import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/test_l10n.dart';
import '../../helpers/trends_tiles.dart';

// #1362: the Trends calorie chart and its tooltip must follow the energy
// unit setting, as the rest of the app does.

class _FakeGetTrackedDayUsecase extends Fake implements GetTrackedDayUsecase {}

class _FakeGetWeightLogUsecase extends Fake implements GetWeightLogUsecase {}

class _FakeGetUserUsecase extends Fake implements GetUserUsecase {}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {}

class _FakeGetWaterIntakeUsecase extends Fake
    implements GetWaterIntakeUsecase {}

/// A TrendsBloc pinned to one loaded state: the page's LoadTrendsEvent is
/// ignored so the test controls exactly what the chart plots.
class _SeededTrendsBloc extends TrendsBloc {
  _SeededTrendsBloc(TrendsLoaded seeded)
    : super(
        _FakeGetTrackedDayUsecase(),
        _FakeGetWeightLogUsecase(),
        _FakeGetUserUsecase(),
        _FakeGetConfigUsecase(),
        _FakeGetWaterIntakeUsecase(),
      ) {
    emit(seeded);
  }

  @override
  void add(TrendsEvent event) {}
}

const _trackedKcal = 1039.0;
const _goalKcal = 2000.0;

TrendsLoaded _loadedToday() {
  final now = DateTime.now();
  return _loaded([
    TrackedDayEntity(
      day: DateTime(now.year, now.month, now.day),
      calorieGoal: _goalKcal,
      caloriesTracked: _trackedKcal,
    ),
  ]);
}

TrendsLoaded _loaded(List<TrackedDayEntity> days) {
  return TrendsLoaded(
    rangeDays: 7,
    windowDays: 7,
    days: days,
    priorWeek: const [],
    weight: const [],
    bodyWeightUnit: BodyWeightUnit.kg,
    targetWeightKg: null,
    waterByDay: const {},
    waterGoalMl: 0,
  );
}

Future<LineChart> _pumpCaloriesChart(
  WidgetTester tester, {
  required EnergyUnit energyUnit,
}) async {
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(energyUnit: energyUnit),
      child: const MaterialApp(
        localizationsDelegates: [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: Scaffold(body: TrendsPage()),
      ),
    ),
  );
  await tester.pump();
  // The calorie card is on the page the calories tile opens.
  await openTrendsTile(tester, 'calories');
  // The calorie card is the first line chart on the page.
  return tester.widgetList<LineChart>(find.byType(LineChart)).first;
}

String _tooltipFor(LineChart chart, FlSpot spot) {
  final bar = chart.data.lineBarsData.first;
  final items = chart.data.lineTouchData.touchTooltipData.getTooltipItems([
    LineBarSpot(bar, 0, spot),
  ]);
  return items.single!.text;
}

void main() {
  setUp(() {
    locator.registerSingleton<TrendsBloc>(_SeededTrendsBloc(_loadedToday()));
  });

  tearDown(() async => locator.reset());

  testWidgets('kJ: today\'s point, tooltip and goal line are in kJ', (
    tester,
  ) async {
    final chart = await _pumpCaloriesChart(tester, energyUnit: EnergyUnit.kJ);
    final today = chart.data.lineBarsData.first.spots.last;

    expect(today.y, closeTo(UnitCalc.kcalToKj(_trackedKcal), 0.001));
    expect(_tooltipFor(chart, today), '4347');
    expect(
      chart.data.extraLinesData.horizontalLines.single.y,
      closeTo(UnitCalc.kcalToKj(_goalKcal), 0.001),
    );
  });

  testWidgets('Wh: today\'s point and goal line are in Wh', (tester) async {
    final chart = await _pumpCaloriesChart(tester, energyUnit: EnergyUnit.wh);

    expect(
      chart.data.lineBarsData.first.spots.last.y,
      closeTo(UnitCalc.kcalToWh(_trackedKcal), 0.001),
    );
    expect(
      chart.data.extraLinesData.horizontalLines.single.y,
      closeTo(UnitCalc.kcalToWh(_goalKcal), 0.001),
    );
  });

  testWidgets('kcal: today\'s point, tooltip and goal line stay in kcal', (
    tester,
  ) async {
    final chart = await _pumpCaloriesChart(tester, energyUnit: EnergyUnit.kcal);
    final today = chart.data.lineBarsData.first.spots.last;

    expect(today.y, _trackedKcal);
    expect(_tooltipFor(chart, today), '1039');
    expect(chart.data.extraLinesData.horizontalLines.single.y, _goalKcal);
  });

  // #1641: days imported from another app have no goal.
  group('with a day without a goal in the window', () {
    setUp(() {
      final today = DateUtils.dateOnly(DateTime.now());
      locator.unregister<TrendsBloc>();
      locator.registerSingleton<TrendsBloc>(
        _SeededTrendsBloc(
          _loaded([
            TrackedDayEntity(
              day: DateUtils.addDaysToDate(today, -1),
              calorieGoal: 0,
              caloriesTracked: 1000,
              carbsTracked: 100,
            ),
            TrackedDayEntity(
              day: today,
              calorieGoal: _goalKcal,
              caloriesTracked: _goalKcal,
              carbsGoal: 250,
              carbsTracked: 200,
            ),
          ]),
        ),
      );
    });

    testWidgets('no goal line runs over it', (tester) async {
      final chart = await _pumpCaloriesChart(tester, energyUnit: EnergyUnit.kcal);
      expect(chart.data.extraLinesData.horizontalLines, isEmpty);
    });

    testWidgets('it counts for no streak, and the macros name no goal', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 9000);
      addTearDown(tester.view.reset);
      await _pumpCaloriesChart(tester, energyUnit: EnergyUnit.kcal);
      await closeTrendsPage(tester);
      // Today alone.
      expect(find.text('${l10nEn.trendsBestStreakLabel} 1'), findsOneWidget);
      await openTrendsTile(tester, 'macros');
      // The carbs of both days over the seven of the window, rounded.
      expect(find.text('43 g'), findsOneWidget);
      expect(find.textContaining('43 / '), findsNothing);
    });
  });

  testWidgets('an empty row without a goal does not hide the goal line '
      '(#1641)', (tester) async {
    final today = DateUtils.dateOnly(DateTime.now());
    locator.unregister<TrendsBloc>();
    locator.registerSingleton<TrendsBloc>(
      _SeededTrendsBloc(
        _loaded([
          TrackedDayEntity(
            day: DateUtils.addDaysToDate(today, -1),
            calorieGoal: 0,
            caloriesTracked: 0,
          ),
          TrackedDayEntity(
            day: today,
            calorieGoal: _goalKcal,
            caloriesTracked: _trackedKcal,
          ),
        ]),
      ),
    );
    final chart = await _pumpCaloriesChart(tester, energyUnit: EnergyUnit.kcal);
    expect(chart.data.extraLinesData.horizontalLines.single.y, _goalKcal);
  });
}
