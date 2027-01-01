import 'package:fl_chart/fl_chart.dart';
// The value a touch shows lives in the chart's render object only.
// ignore: implementation_imports
import 'package:fl_chart/src/chart/line_chart/line_chart_renderer.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/weight_trend_chart.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/test_l10n.dart';
import '../../helpers/trends_tiles.dart';

// #1676: while a finger is on a Trends chart, the nearest day's value stays
// up for the whole drag instead of vanishing between two days.

class _FakeGetTrackedDayUsecase extends Fake implements GetTrackedDayUsecase {}

class _FakeGetWeightLogUsecase extends Fake implements GetWeightLogUsecase {}

class _FakeGetUserUsecase extends Fake implements GetUserUsecase {}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {}

class _FakeGetWaterIntakeUsecase extends Fake
    implements GetWaterIntakeUsecase {}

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

final _today = DateTime(2026, 6, 15);

DateTime _daysAgo(int days) =>
    DateTime(_today.year, _today.month, _today.day - days);

/// Every day of the range is logged unless [loggedDaysAgo] names the days
/// that are.
Future<void> _pump(
  WidgetTester tester,
  _Chart chart, {
  int rangeDays = 7,
  List<int>? loggedDaysAgo,
  TextDirection textDirection = TextDirection.ltr,
  Size surface = const Size(400, 3000),
}) async {
  tester.view.physicalSize = surface;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  DayBoundaryCalc.clock = () => _today;
  WeightTrendChart.clock = () => _today;
  final logged = loggedDaysAgo ?? [for (var i = 0; i < rangeDays; i++) i];
  locator.registerSingleton<TrendsBloc>(
    _SeededTrendsBloc(
      TrendsLoaded(
        rangeDays: rangeDays,
        windowDays: rangeDays,
        days: [
          for (final i in logged)
            TrackedDayEntity(
              day: _daysAgo(i),
              calorieGoal: 2000,
              caloriesTracked: 1500 + i * 10,
            ),
        ],
        priorWeek: const [],
        weight: [
          for (final i in logged)
            WeightLogEntity(date: _daysAgo(i), weightKg: 80 + (i % 5) * 0.4),
        ],
        bodyWeightUnit: BodyWeightUnit.kg,
        targetWeightKg: null,
        waterByDay: {for (final i in logged) _daysAgo(i): 1000 + i * 10},
        waterGoalMl: 2000,
      ),
    ),
  );
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(usesKilojoules: false),
      child: MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        // Around the navigator, so a page it opens has the direction too.
        builder: (_, child) =>
            Directionality(textDirection: textDirection, child: child!),
        home: const Scaffold(body: TrendsPage()),
      ),
    ),
  );
  await tester.pump();
  await openTrendsTile(tester, chart.name);
}

enum _Chart {
  calories,
  water,
  weight;

  String get title => switch (this) {
    calories => l10nEn.trendsCaloriesLabel,
    water => l10nEn.trendsWaterLabel,
    weight => l10nEn.weightHistoryWeightLabel,
  };
}

/// The plot itself, without the axis labels around it.
Finder _plot(_Chart chart) => find.descendant(
  of: find.ancestor(of: find.text(chart.title), matching: find.byType(AppCard)),
  matching: find.byType(LineChartLeaf),
);

LineChartData _drawn(WidgetTester tester, _Chart chart) =>
    tester.renderObject<RenderLineChart>(_plot(chart)).data;

/// The days whose value is in the tooltip, one per series; empty when no
/// value is up. Also checks that the marker sits on the same days.
Set<double> _shownDays(WidgetTester tester, _Chart chart) {
  final data = _drawn(tester, chart);
  final tooltip = {
    for (final shown in data.showingTooltipIndicators)
      for (final spot in shown.showingSpots) spot.x,
  };
  final marked = {
    for (final bar in data.lineBarsData)
      for (final index in bar.showingIndicators) bar.spots[index].x,
  };
  expect(marked, tooltip, reason: 'marker and value belong to the same day');
  return tooltip;
}

/// Where day [x] sits on the screen.
double _dayDx(WidgetTester tester, _Chart chart, double x) {
  final rect = tester.getRect(_plot(chart));
  final data = _drawn(tester, chart);
  return rect.left + rect.width * (x - data.minX) / (data.maxX - data.minX);
}

/// The distance from [dx] to the closest day with a point.
double _closest(WidgetTester tester, _Chart chart, double dx) => [
  for (final spot in _drawn(tester, chart).lineBarsData.first.spots)
    (_dayDx(tester, chart, spot.x) - dx).abs(),
].reduce((a, b) => a < b ? a : b);

/// Exactly one day is up, and no other day with a point is closer.
void _expectNearestShown(WidgetTester tester, _Chart chart, double dx) {
  final shown = _shownDays(tester, chart);
  expect(shown, hasLength(1), reason: 'one day shown with the finger at $dx');
  expect(
    (_dayDx(tester, chart, shown.single) - dx).abs(),
    closeTo(_closest(tester, chart, dx), 0.001),
    reason: 'day ${shown.single} shown with the finger at $dx',
  );
}

/// Puts a finger on the first day, optionally holds it, and drags it to past
/// the right edge and back to past the left one in [step] px moves, checking
/// the value after each.
///
/// Without a hold, Flutter tells a drag from a tap or a scroll only after
/// [kPanSlop], so until then the day under the first touch stays up.
Future<void> _dragAcross(
  WidgetTester tester,
  _Chart chart, {
  required bool hold,
  double step = 3,
}) async {
  final rect = tester.getRect(_plot(chart));
  var position = Offset(rect.left + 1, rect.center.dy);
  final gesture = await tester.startGesture(position);
  await tester.pump();
  if (hold) await tester.pump(const Duration(milliseconds: 600));
  _expectNearestShown(tester, chart, position.dx);

  final start = position.dx;
  final firstDay = _shownDays(tester, chart).single;
  var recognised = hold;

  Future<void> moveTo(double dx) async {
    position = Offset(dx, position.dy);
    await gesture.moveTo(position);
    await tester.pump(const Duration(milliseconds: 16));
    if (recognised || dx - start > kPanSlop) {
      recognised = true;
      _expectNearestShown(tester, chart, dx);
    } else {
      expect(_shownDays(tester, chart), {
        firstDay,
      }, reason: 'the first day stays up with the finger at $dx');
    }
  }

  for (var dx = position.dx; dx < rect.right + 14; dx += step) {
    await moveTo(dx);
  }
  for (var dx = position.dx; dx > rect.left - 14; dx -= step) {
    await moveTo(dx);
  }

  await gesture.up();
  await tester.pump();
  expect(_shownDays(tester, chart), isEmpty, reason: 'gone once lifted');
}

void main() {
  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    WeightTrendChart.clock = DateTime.now;
    await locator.reset();
  });

  for (final chart in _Chart.values) {
    group(chart.name, () {
      for (final hold in [true, false]) {
        final how = hold ? 'held then dragged' : 'dragged straight away';

        testWidgets('7 days, $how: the nearest day stays up', (tester) async {
          await _pump(tester, chart);
          await _dragAcross(tester, chart, hold: hold);
        });

        testWidgets('30 days, $how: the nearest day stays up', (tester) async {
          await _pump(tester, chart, rangeDays: 30);
          await _dragAcross(tester, chart, hold: hold);
        });
      }

      testWidgets('a year: the nearest day stays up', (tester) async {
        await _pump(tester, chart, rangeDays: 365);
        await _dragAcross(tester, chart, hold: true, step: 7);
      });

      testWidgets('right-to-left: the nearest day stays up', (tester) async {
        await _pump(tester, chart, textDirection: TextDirection.rtl);
        await _dragAcross(tester, chart, hold: true);
      });

      testWidgets('days without data: the nearest day stays up', (
        tester,
      ) async {
        await _pump(
          tester,
          chart,
          rangeDays: 30,
          loggedDaysAgo: [2, 3, 14, 27],
        );
        await _dragAcross(tester, chart, hold: true);
      });

      testWidgets('a vertical drag on the chart scrolls the page', (
        tester,
      ) async {
        await _pump(tester, chart, surface: const Size(400, 300));
        await tester.scrollUntilVisible(
          _plot(chart),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        final position = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        final before = position.pixels;

        final gesture = await tester.startGesture(
          tester.getCenter(_plot(chart)),
        );
        await tester.pump();
        for (var i = 0; i < 10; i++) {
          await gesture.moveBy(const Offset(0, 8));
          await tester.pump(const Duration(milliseconds: 16));
        }

        expect(position.pixels, lessThan(before - 40));
        expect(
          _shownDays(tester, chart),
          isEmpty,
          reason: 'a scroll is not a touch on a day',
        );
        await gesture.up();
        await tester.pump();
      });
    });
  }

  testWidgets('nothing logged: the cards say so instead of drawing a chart', (
    tester,
  ) async {
    await _pump(tester, _Chart.calories, loggedDaysAgo: []);
    expect(find.byType(LineChart), findsNothing);
    expect(find.text(l10nEn.trendsNoCaloriesInRange), findsOneWidget);

    await closeTrendsPage(tester);
    await openTrendsTile(tester, 'water');
    expect(find.byType(LineChart), findsNothing);
    expect(find.text(l10nEn.trendsNoWaterInRange), findsOneWidget);

    await closeTrendsPage(tester);
    await openTrendsTile(tester, 'weight');
    expect(find.byType(LineChart), findsNothing);
  });
}
