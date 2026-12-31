import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/logged_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/trends/domain/entity/nutrient_day_entity.dart';
import 'package:opennutritracker/features/trends/domain/entity/trends_nutrient.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/test_l10n.dart';
import '../../helpers/trends_tiles.dart';

class _FakeGetTrackedDayUsecase extends Fake implements GetTrackedDayUsecase {}

class _FakeGetWeightLogUsecase extends Fake implements GetWeightLogUsecase {}

class _FakeGetUserUsecase extends Fake implements GetUserUsecase {}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {}

class _FakeGetWaterIntakeUsecase extends Fake
    implements GetWaterIntakeUsecase {}

/// A TrendsBloc that answers each range with a canned state, so a pill's
/// effect on the tiles can be asserted without the use cases.
class _RangedTrendsBloc extends TrendsBloc {
  final List<int> loads = [];
  final TrendsLoaded Function(int windowDays, int rangeDays) stateFor;

  _RangedTrendsBloc(this.stateFor)
    : super(
        _FakeGetTrackedDayUsecase(),
        _FakeGetWeightLogUsecase(),
        _FakeGetUserUsecase(),
        _FakeGetConfigUsecase(),
        _FakeGetWaterIntakeUsecase(),
      ) {
    emit(stateFor(7, 7));
  }

  bool previousProfile = false;

  @override
  bool get isOfPreviousProfile => previousProfile;

  void show(TrendsState state) => emit(state);

  @override
  void add(TrendsEvent event) {
    if (event is RefreshTrendsEvent) emit(stateFor(7, 7));
    if (event is LoadTrendsEvent) {
      loads.add(event.rangeDays);
      // "All" resolves to the week of data the states hold.
      emit(
        stateFor(event.rangeDays == 0 ? 7 : event.rangeDays, event.rangeDays),
      );
    }
  }
}

DateTime _ago(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - days);
}

DateTime _today() => _ago(0);

TrackedDayEntity _day(
  int daysAgo, {
  required double kcal,
  required double goal,
  required double macros,
}) => TrackedDayEntity(
  day: _ago(daysAgo),
  calorieGoal: goal,
  caloriesTracked: kcal,
  carbsTracked: macros,
  fatTracked: macros,
  proteinTracked: macros,
);

const _allTiles = [
  'calories',
  'macros',
  'nutrients',
  'water',
  'weight',
  'body-fat',
];

/// Every tile and card, with data on each day; every other day has a
/// nutrient value: 20 g, or 3 g of fiber.
TrendsLoaded _full(
  int windowDays,
  int rangeDays, {
  List<TrendsNutrient> nutrients = TrendsNutrient.values,
  Map<String, NutrientDayEntity>? Function()? nutrientDays,
  List<WeightLogEntity>? weight,
  List<BodyFatLogEntity>? bodyFat,
}) => TrendsLoaded(
  rangeDays: rangeDays,
  windowDays: windowDays,
  days: [
    for (var i = 0; i < windowDays; i++)
      _day(i, kcal: 2400, goal: 2500, macros: 120),
  ],
  priorWeek: const [],
  weight:
      weight ??
      [
        for (var i = 20; i >= 0; i--)
          WeightLogEntity(date: _ago(i), weightKg: 80 + i / 10),
      ],
  bodyFat:
      bodyFat ??
      [
        for (var i = 20; i >= 0; i--)
          BodyFatLogEntity(day: _ago(i), percent: 22 + i / 10),
      ],
  bodyWeightUnit: BodyWeightUnit.kg,
  targetWeightKg: 75,
  waterByDay: {for (var i = 0; i < windowDays; i++) _ago(i): 1500 + i % 9},
  waterGoalMl: 2500,
  loggedDays: {
    for (var i = 0; i < windowDays; i++)
      DayBoundaryCalc.dayKeyOf(_ago(i), 0): const LoggedDayEntity(
        entries: 2,
        withEnergy: 2,
        withCarbs: 1,
        withFat: 2,
        withProtein: 2,
      ),
  },
  nutrientDays: nutrientDays != null
      ? nutrientDays()
      : {
          for (var i = 0; i < windowDays; i += 2)
            DayBoundaryCalc.dayKeyOf(_ago(i), 0): NutrientDayEntity()
              ..addEntry((n) => n == TrendsNutrient.fiber ? 3 : 20),
        },
  nutrients: nutrients,
);

/// Today alone is logged: 1400 kcal of a 2000 goal, 70 g each of carbs, fat
/// and protein, 1400 ml of water, one 80 kg weigh-in. [imperial] asks for
/// fl oz and, unless [unit] says otherwise, pounds; [empty] logs nothing.
TrendsLoaded _loaded(
  int windowDays, {
  int? rangeDays,
  bool imperial = false,
  BodyWeightUnit? unit,
  bool empty = false,
  List<TrackedDayEntity>? days,
}) => TrendsLoaded(
  rangeDays: rangeDays ?? windowDays,
  windowDays: windowDays,
  days: days ?? [if (!empty) _day(0, kcal: 1400, goal: 2000, macros: 70)],
  priorWeek: const [],
  weight: [if (!empty) WeightLogEntity(date: _today(), weightKg: 80)],
  bodyWeightUnit: unit ?? (imperial ? BodyWeightUnit.lb : BodyWeightUnit.kg),
  targetWeightKg: null,
  waterByDay: {if (!empty) _today(): 1400},
  waterGoalMl: 2000,
  usesImperialFoodUnits: imperial,
);

Future<_RangedTrendsBloc> _pump(
  WidgetTester tester, {
  Size size = const Size(1080, 2400),
  double textScale = 1,
  bool usesKilojoules = false,
  Locale? locale,
  TrendsLoaded Function(int windowDays, int rangeDays)? stateFor,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final bloc = _RangedTrendsBloc(
    stateFor ??
        (windowDays, rangeDays) => _loaded(windowDays, rangeDays: rangeDays),
  );
  locator.registerSingleton<TrendsBloc>(bloc);
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(usesKilojoules: usesKilojoules),
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(body: TrendsPage()),
      ),
    ),
  );
  await tester.pump();
  return bloc;
}

Finder _inTile(String metric, String text) =>
    find.descendant(of: trendsTile(metric), matching: find.text(text));

void main() {
  tearDown(() async => locator.reset());

  testWidgets('a tile a metric, each with its headline for the range', (
    tester,
  ) async {
    await _pump(tester);

    // A week: 1400 kcal, 70 g and 1400 ml over 7 days.
    expect(_inTile('calories', '200 / 2000 kcal'), findsOneWidget);
    expect(_inTile('macros', '10 ${l10nEn.gramUnit}'), findsNWidgets(3));
    expect(_inTile('weight', '80 ${l10nEn.kgLabel}'), findsOneWidget);
    expect(_inTile('water', l10nEn.waterChipLabel(200, 2000)), findsOneWidget);
    // The streak card stays above the tiles; the charts are behind them.
    expect(find.text(l10nEn.trendsDayStreakLabel), findsOneWidget);
    expect(find.byType(LineChart), findsNothing);
  });

  testWidgets('the tiles read in kJ, pounds and fl oz when chosen', (
    tester,
  ) async {
    await _pump(
      tester,
      usesKilojoules: true,
      stateFor: (w, r) => _loaded(w, rangeDays: r, imperial: true),
    );

    // 200 of 2000 kcal; 80 kg; 200 of 2000 ml.
    expect(_inTile('calories', '837 / 8368 ${l10nEn.kjLabel}'), findsOneWidget);
    expect(_inTile('weight', '176.4 ${l10nEn.lbsLabel}'), findsOneWidget);
    expect(_inTile('water', l10nEn.waterChipLabelFlOz(7, 68)), findsOneWidget);
  });

  testWidgets('a range pill reloads at that range and the tiles follow', (
    tester,
  ) async {
    final bloc = await _pump(tester);

    await tester.tap(find.text(l10nEn.trendsRangeMonthLabel));
    await tester.pump();

    expect(bloc.loads, [7, 30]);
    // A month: the same day's intake over 30 days.
    expect(_inTile('calories', '47 / 2000 kcal'), findsOneWidget);
    expect(_inTile('macros', '2 ${l10nEn.gramUnit}'), findsNWidgets(3));
    expect(_inTile('water', l10nEn.waterChipLabel(47, 2000)), findsOneWidget);
  });

  for (final (metric, title, cardText) in [
    ('calories', l10nEn.trendsCaloriesLabel, l10nEn.goalLabel),
    ('macros', l10nEn.trendsMacrosLabel, l10nEn.trendsDailyAverageLabel),
    ('weight', l10nEn.weightHistoryWeightLabel, l10nEn.weightHistoryAddEntry),
    ('water', l10nEn.trendsWaterLabel, l10nEn.waterChipLabel(200, 2000)),
  ]) {
    testWidgets('the $metric tile opens its page', (tester) async {
      await _pump(tester);

      await tester.tap(trendsTile(metric));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(AppBar, title), findsOneWidget);
      expect(trendsTile(metric), findsNothing);
      // The metric's card from the Trends page, with the range pills.
      final shown = cardText == l10nEn.weightHistoryAddEntry
          ? find.byTooltip(cardText)
          : find.text(cardText);
      expect(shown, findsWidgets);
      expect(find.text(l10nEn.trendsRangeWeekLabel), findsOneWidget);
    });
  }

  testWidgets('a range picked on a metric page reloads that page', (
    tester,
  ) async {
    final bloc = await _pump(tester);
    await tester.tap(trendsTile('water'));
    await tester.pumpAndSettle();

    await tester.tap(find.text(l10nEn.trendsRangeMonthLabel));
    await tester.pump();

    expect(bloc.loads, [7, 30]);
    expect(find.text(l10nEn.waterChipLabel(47, 2000)), findsOneWidget);
  });

  testWidgets('at twice the font on a narrow screen nothing overflows', (
    tester,
  ) async {
    await _pump(tester, size: const Size(360, 3000), textScale: 2);

    expect(tester.takeException(), isNull);
    // One tile a row: the weight tile sits below the macros tile.
    expect(
      tester.getTopLeft(trendsTile('weight')).dy,
      greaterThan(tester.getBottomLeft(trendsTile('macros')).dy),
    );
    expect(
      tester.getTopLeft(trendsTile('weight')).dx,
      tester.getTopLeft(trendsTile('calories')).dx,
    );

    await tester.tap(trendsTile('calories'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('6M, 1Y and All reload at 180, 365 and every day', (
    tester,
  ) async {
    final bloc = await _pump(tester);

    for (final label in [
      l10nEn.trendsRangeSixMonthsLabel,
      l10nEn.trendsRangeYearLabel,
      l10nEn.allItemsLabel,
    ]) {
      await tester.tap(find.text(label));
      await tester.pump();
    }

    expect(bloc.loads, [7, 180, 365, 0]);
  });

  testWidgets('with nothing logged the tiles show no goal and no weight', (
    tester,
  ) async {
    await _pump(
      tester,
      stateFor: (w, r) => _loaded(w, rangeDays: r, empty: true),
    );

    // No day carries a goal, so none is shown.
    expect(_inTile('calories', '0 ${l10nEn.kcalLabel}'), findsOneWidget);
    expect(_inTile('macros', '0 ${l10nEn.gramUnit}'), findsNWidgets(3));
    expect(_inTile('weight', '–'), findsOneWidget);
    expect(_inTile('water', l10nEn.waterChipLabel(0, 2000)), findsOneWidget);

    await tester.tap(trendsTile('calories'));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.goalLabel), findsNothing);
    expect(find.text('0 ${l10nEn.kcalLabel}'), findsOneWidget);
  });

  testWidgets('a range picked on a metric page holds on the overview', (
    tester,
  ) async {
    final bloc = await _pump(tester);
    await tester.tap(trendsTile('calories'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.trendsRangeMonthLabel));
    await tester.pump();

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(bloc.loads, [7, 30]);
    expect(
      tester
          .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
          .selected,
      {30},
    );
    expect(_inTile('calories', '47 / 2000 kcal'), findsOneWidget);
    expect(_inTile('water', l10nEn.waterChipLabel(47, 2000)), findsOneWidget);
  });

  testWidgets('two tiles a row on a small phone, one with larger text', (
    tester,
  ) async {
    await _pump(tester, size: const Size(360, 3000));
    expect(
      tester.getTopLeft(trendsTile('macros')).dy,
      tester.getTopLeft(trendsTile('calories')).dy,
    );

    await tester.pumpWidget(const SizedBox());
    await locator.reset();
    await _pump(tester, size: const Size(360, 3000), textScale: 1.4);
    expect(
      tester.getTopLeft(trendsTile('macros')).dy,
      greaterThan(tester.getBottomLeft(trendsTile('calories')).dy),
    );
  });

  testWidgets('an odd last tile takes the whole row', (tester) async {
    await _pump(tester, stateFor: (w, r) => _full(w, r, nutrients: const []));
    // Calories, macros, water, weight, body fat.
    expect(
      tester.getSize(trendsTile('body-fat')).width,
      greaterThan(2 * tester.getSize(trendsTile('water')).width),
    );
  });

  // The words of both languages are wide, and kJ, stones and a year of
  // four-digit figures are the widest values.
  for (final language in ['en', 'de']) {
    for (final scale in [1.0, 1.4, 2.0]) {
      testWidgets('nothing overflows on a 360x640 phone at ${scale}x in '
          '$language', (tester) async {
        await _pump(
          tester,
          size: const Size(360, 640),
          textScale: scale,
          usesKilojoules: true,
          locale: Locale(language),
          stateFor: (w, r) => _full(365, 365),
        );
        expect(tester.takeException(), isNull);

        for (final metric in _allTiles) {
          await openTrendsTile(tester, metric);
          final list = find.byType(Scrollable).first;
          await tester.fling(list, const Offset(0, -3000), 5000);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: metric);
          await closeTrendsPage(tester);
        }
      });
    }
  }

  testWidgets('every tile and the pills have their identifier, and a tile is '
      'a button that says its figure', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, stateFor: _full);

    for (final metric in _allTiles) {
      final node = tester.getSemantics(
        find.bySemanticsIdentifier('trends-tile-$metric'),
      );
      expect(node.flagsCollection.isButton, isTrue, reason: metric);
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
        reason: metric,
      );
    }
    expect(find.bySemanticsIdentifier('trends-range-selector'), findsOneWidget);
    expect(
      tester
          .getSemantics(find.bySemanticsIdentifier('trends-tile-weight'))
          .label,
      contains('80 ${l10nEn.kgLabel}'),
    );
    semantics.dispose();
  });

  testWidgets('a tile and the card on its page show one figure, rounded '
      'alike', (tester) async {
    await _pump(
      tester,
      stateFor: (w, r) => _loaded(
        w,
        rangeDays: r,
        // 74.2 / 7 = 10.6 g, 4200 / 7 = 600 kcal.
        days: [_day(0, kcal: 4200, goal: 2000, macros: 74.2)],
      ),
    );
    expect(_inTile('macros', '11 g'), findsNWidgets(3));
    expect(_inTile('calories', '600 / 2000 kcal'), findsOneWidget);

    await openTrendsTile(tester, 'macros');
    expect(find.text('11 / 0 g'), findsNWidgets(3));
    await closeTrendsPage(tester);
    await openTrendsTile(tester, 'calories');
    expect(find.text('600 kcal'), findsOneWidget);
    expect(find.text('2000 kcal'), findsOneWidget);
  });

  testWidgets('with an eaten day that has no goal, neither the tile nor its '
      'page names one (#1641)', (tester) async {
    await _pump(
      tester,
      stateFor: (w, r) => _loaded(
        w,
        rangeDays: r,
        days: [
          _day(0, kcal: 1400, goal: 2000, macros: 70),
          _day(1, kcal: 1400, goal: 0, macros: 70),
        ],
      ),
    );
    expect(_inTile('calories', '400 kcal'), findsOneWidget);

    await openTrendsTile(tester, 'calories');
    expect(find.text('400 kcal'), findsOneWidget);
    expect(find.text(l10nEn.goalLabel), findsNothing);
  });

  testWidgets('with nothing logged the calories and water tiles say so', (
    tester,
  ) async {
    await _pump(
      tester,
      stateFor: (w, r) => _loaded(w, rangeDays: r, empty: true),
    );
    expect(_inTile('calories', l10nEn.trendsNoCaloriesInRange), findsOneWidget);
    expect(_inTile('water', l10nEn.trendsNoWaterInRange), findsOneWidget);
  });

  group('the nutrients tile', () {
    testWidgets('shows the picked nutrient as its page does, and the pick '
        'outlives the page', (tester) async {
      await _pump(tester, stateFor: _full);
      // Every other day has 20 g: the average of the days with a value.
      expect(_inTile('nutrients', l10nEn.carbsLabel), findsOneWidget);
      expect(_inTile('nutrients', '20 g'), findsOneWidget);
      expect(
        _inTile('nutrients', l10nEn.trendsPeriodBasedOnDays(4)),
        findsOneWidget,
      );

      await openTrendsTile(tester, 'nutrients');
      expect(
        find.text(l10nEn.trendsNutrientAverage('20 g', 4, 4)),
        findsOneWidget,
      );
      await tester.tap(find.byType(DropdownButton<TrendsNutrient>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.fiberLabel).last);
      await tester.pumpAndSettle();
      await closeTrendsPage(tester);

      expect(_inTile('nutrients', l10nEn.fiberLabel), findsOneWidget);
      expect(_inTile('nutrients', '3.0 g'), findsOneWidget);

      await openTrendsTile(tester, 'nutrients');
      expect(
        tester
            .widget<DropdownButton<TrendsNutrient>>(
              find.byType(DropdownButton<TrendsNutrient>),
            )
            .value,
        TrendsNutrient.fiber,
      );
    });

    testWidgets('tells unread, unlogged and unknown apart', (tester) async {
      final unknown = NutrientDayEntity()..addEntry((_) => null);
      for (final (days, text) in [
        (null, l10nEn.errorLoadingNutrients),
        (<String, NutrientDayEntity>{}, l10nEn.trendsPeriodNothingLogged),
        (
          {DayBoundaryCalc.dayKeyOf(_today(), 0): unknown},
          l10nEn.trendsNutrientNoValue,
        ),
      ]) {
        await _pump(
          tester,
          stateFor: (w, r) => _full(w, r, nutrientDays: () => days),
        );
        expect(_inTile('nutrients', text), findsOneWidget);
        expect(_inTile('nutrients', '–'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await locator.reset();
      }
    });

    testWidgets('is left out when the settings offer no nutrient', (
      tester,
    ) async {
      await _pump(tester, stateFor: (w, r) => _full(w, r, nutrients: const []));
      expect(trendsTile('nutrients'), findsNothing);
      expect(trendsTile('macros'), findsOneWidget);
    });
  });

  testWidgets('the weight and body fat tiles date the last reading and skip '
      'one from the future', (tester) async {
    final date = DateFormat.yMMMd('en').format(_ago(40));
    await _pump(
      tester,
      stateFor: (w, r) => _full(
        w,
        r,
        weight: [
          WeightLogEntity(date: _ago(40), weightKg: 82),
          WeightLogEntity(date: _ago(-2), weightKg: 60),
        ],
        bodyFat: [
          // Not stored in order.
          BodyFatLogEntity(day: _ago(-2), percent: 9),
          BodyFatLogEntity(day: _ago(40), percent: 22.5),
          BodyFatLogEntity(day: _ago(50), percent: 25),
        ],
      ),
    );
    expect(_inTile('weight', '82 ${l10nEn.kgLabel}'), findsOneWidget);
    expect(_inTile('weight', date), findsOneWidget);
    expect(_inTile('body-fat', '22.5%'), findsOneWidget);
    expect(_inTile('body-fat', date), findsOneWidget);
  });

  testWidgets('the longer ranges plot a point a day, without a dot on each', (
    tester,
  ) async {
    await _pump(tester, stateFor: _full);
    await openTrendsTile(tester, 'water');
    for (final (label, days, dots) in [
      ('1M', 30, true),
      ('6M', 180, false),
      ('1Y', 365, false),
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      final bar = tester
          .widget<LineChart>(find.byType(LineChart))
          .data
          .lineBarsData
          .single;
      expect(bar.spots, hasLength(days), reason: label);
      expect(bar.dotData.show, dots, reason: label);
    }
  });

  testWidgets('the picked pill is in view where not all fit', (tester) async {
    await _pump(
      tester,
      size: const Size(320, 1200),
      textScale: 2,
      stateFor: (w, r) => _loaded(w, rangeDays: 0),
    );
    await tester.pump();
    void expectAllPillInView() {
      final pill = tester.getRect(find.text(l10nEn.allItemsLabel));
      expect(pill.left, greaterThanOrEqualTo(0));
      expect(pill.right, lessThanOrEqualTo(320));
    }

    expectAllPillInView();
    await openTrendsTile(tester, 'weight');
    expectAllPillInView();
  });

  group('an open page', () {
    testWidgets('keeps its card while a reload runs, then shows the result', (
      tester,
    ) async {
      final bloc = await _pump(tester);
      await openTrendsTile(tester, 'water');

      bloc.show(const TrendsLoading());
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(l10nEn.waterChipLabel(200, 2000)), findsOneWidget);

      bloc.show(_loaded(30));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.waterChipLabel(47, 2000)), findsOneWidget);
    });

    testWidgets('says when a reload failed, and its retry brings the card '
        'back', (tester) async {
      final bloc = await _pump(tester);
      await openTrendsTile(tester, 'water');

      bloc.show(const TrendsFailed('boom'));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.errorLoadingTrends), findsOneWidget);
      expect(find.byType(LineChart), findsNothing);

      await tester.tap(find.bySemanticsIdentifier('trends-retry'));
      await tester.pumpAndSettle();
      expect(find.byType(LineChart), findsOneWidget);
    });

    testWidgets('never shows the previous profile\'s charts', (tester) async {
      final bloc = await _pump(tester);
      await openTrendsTile(tester, 'water');

      bloc.previousProfile = true;
      bloc.show(_loaded(30));
      // One frame for the state to arrive, one to draw it.
      await tester.pump();
      await tester.pump();
      expect(find.byType(LineChart), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });
  });
}
