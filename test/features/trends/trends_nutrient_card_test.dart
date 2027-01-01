import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/trends/domain/entity/nutrient_day_entity.dart';
import 'package:opennutritracker/features/trends/domain/entity/trends_nutrient.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/nutrient_trend_card.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/seeded_trends_bloc.dart';
import '../../helpers/test_l10n.dart';
import '../../helpers/trends_tiles.dart';

// #1507: one chart on Trends for whichever nutrient is picked. Three things
// must stay apart: nothing logged, logged without a value, and a measured 0.

final _today = DateTime(2026, 6, 15);

/// One day's foods, by their value for each nutrient; null is unknown.
NutrientDayEntity _day(List<Map<TrendsNutrient, double?>> foods) {
  final day = NutrientDayEntity();
  for (final food in foods) {
    day.addEntry((nutrient) => food[nutrient]);
  }
  return day;
}

NutrientDayEntity _fiber(List<double?> values) => _day([
  for (final v in values) {TrendsNutrient.fiber: v},
]);

TrendsLoaded _state(
  Map<String, NutrientDayEntity>? days, {
  int windowDays = 7,
  int dayStartMinutes = 0,
  List<TrendsNutrient> nutrients = const [
    TrendsNutrient.fiber,
    TrendsNutrient.sodium,
  ],
}) => TrendsLoaded(
  rangeDays: windowDays,
  windowDays: windowDays,
  days: const [],
  priorWeek: const [],
  weight: const [],
  bodyWeightUnit: BodyWeightUnit.kg,
  targetWeightKg: null,
  waterByDay: const {},
  waterGoalMl: 2000,
  dayStartMinutes: dayStartMinutes,
  nutrientDays: days,
  nutrients: nutrients,
);

Future<SeededTrendsBloc> _pump(
  WidgetTester tester,
  TrendsLoaded state, {
  Size surface = const Size(400, 3000),
  bool usesKilojoules = false,
  DateTime? now,
}) async {
  tester.view.physicalSize = surface;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  DayBoundaryCalc.clock = () => now ?? _today.add(const Duration(hours: 12));
  final bloc = SeededTrendsBloc(state);
  locator.registerSingleton<TrendsBloc>(bloc);
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(usesKilojoules: usesKilojoules),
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
  await tester.pump();
  await openTrendsTile(tester, 'nutrients');
  return bloc;
}

final _card = find.byType(NutrientTrendCard);

Finder _inCard(Finder finder) => find.descendant(of: _card, matching: finder);

LineChartBarData _bar(WidgetTester tester) => tester
    .widget<LineChart>(_inCard(find.byType(LineChart)))
    .data
    .lineBarsData
    .single;

/// The plotted value of each day; null where the line has a gap.
List<double?> _values(WidgetTester tester) => [
  for (final spot in _bar(tester).spots) spot.isNull() ? null : spot.y,
];

/// The days with a dot, and whether it is the open one of a total that can be
/// too low.
Map<int, bool> _openDots(WidgetTester tester) {
  final bar = _bar(tester);
  return {
    for (final (i, spot) in bar.spots.indexed)
      if (!spot.isNull() && bar.dotData.checkToShowDot(spot, bar))
        i:
            (bar.dotData.getDotPainter(spot, 0, bar, i) as FlDotCirclePainter)
                .color !=
            bar.color,
  };
}

/// What a touch on day [index] shows.
String _tooltip(WidgetTester tester, int index) {
  final chart = tester.widget<LineChart>(_inCard(find.byType(LineChart)));
  final bar = chart.data.lineBarsData.single;
  return chart.data.lineTouchData.touchTooltipData
      .getTooltipItems([LineBarSpot(bar, 0, bar.spots[index])])
      .single!
      .text;
}

Future<void> _pick(WidgetTester tester, String label) async {
  await tester.tap(_inCard(find.byType(DropdownButton<TrendsNutrient>)));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await locator.reset();
  });

  testWidgets('no entries: says so and draws no chart', (tester) async {
    await _pump(tester, _state({}));

    expect(_inCard(find.text(l10nEn.trendsPeriodNothingLogged)), findsOne);
    expect(_inCard(find.byType(LineChart)), findsNothing);
  });

  testWidgets('entries outside the range only: nothing logged', (tester) async {
    await _pump(
      tester,
      _state({
        '2026-06-08': _fiber([3]),
        '2026-06-16': _fiber([4]),
      }),
    );

    expect(_inCard(find.text(l10nEn.trendsPeriodNothingLogged)), findsOne);
  });

  testWidgets('only foods without the value: unknown, not a flat zero', (
    tester,
  ) async {
    await _pump(
      tester,
      _state({
        '2026-06-14': _fiber([null, null]),
      }),
    );

    expect(_inCard(find.text(l10nEn.trendsNutrientNoValue)), findsOne);
    expect(_inCard(find.byType(LineChart)), findsNothing);
  });

  testWidgets('a gap for no entries and for no value, 0 for a measured zero', (
    tester,
  ) async {
    await _pump(
      tester,
      _state({
        '2026-06-09': _fiber([10]),
        // 06-10: nothing logged.
        '2026-06-11': _fiber([0]),
        '2026-06-12': _fiber([null]),
        '2026-06-14': _fiber([20, null]),
        '2026-06-15': _fiber([30]),
      }),
    );

    expect(_values(tester), [10, null, 0, null, null, 20, 30]);
    // (10 + 0 + 20 + 30) / 4, over the days that have a value.
    expect(
      _inCard(find.text(l10nEn.trendsNutrientAverage('15 g', 4, 5))),
      findsOne,
    );
    expect(_inCard(find.text(l10nEn.trendsNutrientIncomplete(1))), findsOne);
    expect(_inCard(find.byIcon(Icons.radio_button_unchecked)), findsOne);
    expect(_openDots(tester), {
      0: false,
      2: false,
      5: true,
      6: false,
    }, reason: 'the incomplete day has the open dot');
    expect(_tooltip(tester, 2), endsWith('0.0 g'));
    expect(_tooltip(tester, 5), endsWith(l10nEn.trendsNutrientAtLeast('20 g')));
    expect(_tooltip(tester, 6), isNot(contains('at least')));
  });

  testWidgets('complete days carry no note about missing values', (
    tester,
  ) async {
    await _pump(
      tester,
      _state({
        '2026-06-15': _fiber([0]),
      }),
    );

    expect(_values(tester).last, 0);
    expect(_inCard(find.byIcon(Icons.radio_button_unchecked)), findsNothing);
  });

  testWidgets('a long range dots only the days no line reaches', (
    tester,
  ) async {
    await _pump(
      tester,
      _state({
        '2026-04-01': _fiber([10, null]),
        '2026-05-01': _fiber([10, null]),
        '2026-05-02': _fiber([10, null]),
        '2026-06-15': _fiber([10]),
      }, windowDays: 90),
    );

    // The window starts on 2026-03-18.
    expect(_openDots(tester), {14: true, 89: false});
    expect(_inCard(find.text(l10nEn.trendsNutrientIncomplete(3))), findsOne);
    expect(
      _inCard(find.byIcon(Icons.radio_button_unchecked)),
      findsNothing,
      reason: 'the open dot is not explained where most days have none',
    );
  });

  testWidgets('before the day starts, the chart ends on the day before', (
    tester,
  ) async {
    await _pump(
      tester,
      _state({
        '2026-06-08': _fiber([1]),
        '2026-06-14': _fiber([7]),
        '2026-06-15': _fiber([9]),
      }, dayStartMinutes: 4 * 60),
      now: DateTime(2026, 6, 15, 2),
    );

    expect(_values(tester), [1, null, null, null, null, null, 7]);
  });

  // Meaningful in a zone with both changes; `just test_dst` runs this file
  // under Europe/Berlin.
  for (final (today, changeDay) in [
    (DateTime(2026, 4, 1), 'spring-forward'),
    (DateTime(2025, 10, 29), 'fall-back'),
  ]) {
    testWidgets('one point per calendar day across a $changeDay', (
      tester,
    ) async {
      await _pump(
        tester,
        _state({
          for (var i = 0; i < 7; i++)
            DayBoundaryCalc.dayKeyOf(
              DateTime.utc(today.year, today.month, today.day - 6 + i),
              0,
            ): _fiber([
              i + 1.0,
            ]),
        }),
        now: DateTime(today.year, today.month, today.day, 9),
      );

      expect(_values(tester), [1, 2, 3, 4, 5, 6, 7]);
    });
  }

  testWidgets('switching nutrient and range quickly shows the last of both', (
    tester,
  ) async {
    final days = {
      '2026-06-01': _day([
        {TrendsNutrient.fiber: 5, TrendsNutrient.sodium: 900},
      ]),
      '2026-06-15': _day([
        {TrendsNutrient.fiber: 7, TrendsNutrient.sodium: 1500},
      ]),
    };
    final bloc = await _pump(tester, _state(days));
    expect(_values(tester).last, 7);

    await _pick(tester, l10nEn.sodiumLabel);
    bloc.show(_state(days, windowDays: 90));
    bloc.show(_state(days, windowDays: 30));
    await tester.pumpAndSettle();

    expect(_values(tester), hasLength(30));
    expect(_values(tester)[15], 900);
    expect(_values(tester).last, 1500);
    expect(_tooltip(tester, 29), endsWith('1500 mg'));

    await _pick(tester, l10nEn.fiberLabel);
    await _pick(tester, l10nEn.sodiumLabel);
    expect(_values(tester).last, 1500);
  });

  testWidgets('the picked nutrient survives scrolling the card away', (
    tester,
  ) async {
    final days = {
      '2026-06-15': _day([
        {TrendsNutrient.fiber: 7, TrendsNutrient.sodium: 1500},
      ]),
    };
    await _pump(tester, _state(days), surface: const Size(400, 200));
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(_card, 200, scrollable: list);
    await tester.ensureVisible(_card);
    await tester.pumpAndSettle();
    await _pick(tester, l10nEn.sodiumLabel);

    final position = tester.state<ScrollableState>(list).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(_card, 200, scrollable: list);
    await tester.pumpAndSettle();

    expect(_values(tester).last, 1500);
  });

  testWidgets('a picked nutrient that gets hidden gives way to the first', (
    tester,
  ) async {
    final days = {
      '2026-06-15': _day([
        {TrendsNutrient.fiber: 7, TrendsNutrient.sodium: 1500},
      ]),
    };
    final bloc = await _pump(tester, _state(days));
    await _pick(tester, l10nEn.sodiumLabel);

    bloc.show(_state(days, nutrients: const [TrendsNutrient.fiber]));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(_values(tester).last, 7);
  });

  testWidgets('a failed read says so and leaves the other cards', (
    tester,
  ) async {
    await _pump(tester, _state(null));

    expect(_inCard(find.text(l10nEn.errorLoadingNutrients)), findsOne);
    await closeTrendsPage(tester);
    expect(find.text(l10nEn.trendsCaloriesLabel), findsOne);
    expect(find.text(l10nEn.trendsWaterLabel), findsOne);
  });

  testWidgets('grams and milligrams do not follow the kJ setting', (
    tester,
  ) async {
    await _pump(
      tester,
      _state({
        '2026-06-15': _fiber([12]),
      }),
      usesKilojoules: true,
    );

    expect(_values(tester).last, 12);
    expect(_tooltip(tester, 6), endsWith('12 g'));
  });

  // The card alone: at this size other Trends cards already overflow.
  testWidgets('fits a 320 dp screen at 2x text, menu included', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    TrendsNutrient? picked;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              StatefulBuilder(
                builder: (_, setState) => NutrientTrendCard(
                  nutrientDays: {
                    '2026-06-14': _day([
                      {TrendsNutrient.polyunsaturatedFat: 12.3},
                      {},
                    ]),
                    '2026-06-15': _day([
                      {TrendsNutrient.polyunsaturatedFat: 3},
                    ]),
                  },
                  nutrients: TrendsNutrient.values,
                  picked: picked,
                  onPicked: (nutrient) => setState(() => picked = nutrient),
                  today: _today,
                  windowDays: 7,
                  palette: AppPalette.light,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(_inCard(find.byType(DropdownButton<TrendsNutrient>)));
    await tester.pumpAndSettle();
    final option = find.text(l10nEn.polyunsaturatedFatLabel).last;
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(_values(tester).last, 3);
    expect(_inCard(find.text(l10nEn.trendsNutrientIncomplete(1))), findsOne);
  });

  testWidgets('a touch on a gap shows the nearest day that has a value', (
    tester,
  ) async {
    await _pump(
      tester,
      _state({
        '2026-06-09': _fiber([10]),
        '2026-06-15': _fiber([30]),
      }),
    );
    final chart = _inCard(find.byType(LineChart));
    final gesture = await tester.startGesture(
      tester.getRect(chart).centerLeft + const Offset(60, 0),
    );
    await tester.pump(const Duration(milliseconds: 600));

    final shown = tester
        .widget<LineChart>(chart)
        .data
        .showingTooltipIndicators
        .single
        .showingSpots
        .single;
    expect(shown.x, 0);
    expect(tester.takeException(), isNull);
    await gesture.up();
    await tester.pump();
  });

  testWidgets('ten years of days still draw', (tester) async {
    final watch = Stopwatch()..start();
    await _pump(
      tester,
      _state({
        for (var i = 0; i < 3650; i++)
          DayBoundaryCalc.dayKeyOf(DateTime.utc(2026, 6, 15 - i), 0): _fiber([
            20.0 + i % 9,
            if (i.isEven) null,
          ]),
      }, windowDays: 3650),
    );
    watch.stop();
    printOnFailure('drawn in ${watch.elapsed}');

    expect(_values(tester).nonNulls, hasLength(3650));
    expect(_openDots(tester), isEmpty);
    // Generous on purpose: it fails on work that grows with the square.
    expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
  });
}
