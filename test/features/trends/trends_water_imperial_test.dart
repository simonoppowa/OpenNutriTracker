import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';

import '../../helpers/seeded_trends_bloc.dart';
import '../../helpers/test_l10n.dart';
import '../../helpers/trends_tiles.dart';

// #1306: the Trends water card follows the food unit preference, the way
// the calorie card follows the energy unit (#1362).

const _todayMl = 1400;
const _goalMl = 2000;

TrendsLoaded _loaded({required bool imperial}) {
  final now = DateTime.now();
  return TrendsLoaded(
    rangeDays: 7,
    windowDays: 7,
    days: const [],
    priorWeek: const [],
    weight: const [],
    bodyWeightUnit: BodyWeightUnit.kg,
    targetWeightKg: null,
    waterByDay: {DateTime(now.year, now.month, now.day): _todayMl},
    waterGoalMl: _goalMl,
    usesImperialFoodUnits: imperial,
  );
}

Future<void> _pump(WidgetTester tester, {required bool imperial}) async {
  // The Trends list is lazy; a tall surface builds the water card too.
  tester.view.physicalSize = const Size(1080, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpSeededTrends(tester, _loaded(imperial: imperial));
  // The water card is on the page the water tile opens.
  await openTrendsTile(tester, 'water');
}

/// The water card's chart is the only one with today's water as its last
/// spot.
LineChart _waterChart(WidgetTester tester, double todayY) => tester
    .widgetList<LineChart>(find.byType(LineChart))
    .firstWhere(
      (c) => (c.data.lineBarsData.first.spots.last.y - todayY).abs() < 0.001,
    );

void main() {
  tearDown(() async => locator.reset());

  testWidgets('imperial: header, points and goal line are in fl oz', (
    tester,
  ) async {
    await _pump(tester, imperial: true);

    // 7-day average 200 ml = 6.8 fl oz, goal 2000 ml = 67.6 fl oz.
    expect(find.text(l10nEn.waterChipLabelFlOz(7, 68)), findsOneWidget);

    final chart = _waterChart(tester, UnitCalc.mlToFlOz(_todayMl.toDouble()));
    expect(
      chart.data.extraLinesData.horizontalLines.single.y,
      closeTo(UnitCalc.mlToFlOz(_goalMl.toDouble()), 0.001),
    );
  });

  testWidgets('metric: header, points and goal line stay in ml', (
    tester,
  ) async {
    await _pump(tester, imperial: false);

    expect(find.text(l10nEn.waterChipLabel(200, _goalMl)), findsOneWidget);

    final chart = _waterChart(tester, _todayMl.toDouble());
    expect(chart.data.extraLinesData.horizontalLines.single.y, _goalMl);
  });
}
