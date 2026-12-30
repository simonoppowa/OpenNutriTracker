import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/day_rating_info_button.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

// #1689: one tap says which days count towards the streak, and why this one
// does or does not.

final _date = DateTime(2026, 6, 15);
final _dayAfter = DateTime(2026, 6, 16);

TrackedDayEntity _day(double kcal, {double goal = 2000}) =>
    TrackedDayEntity(day: _date, calorieGoal: goal, caloriesTracked: kcal);

/// A day with limits of its own, as a weight goal may set them (#548).
class _DayWithOtherLimits extends TrackedDayEntity {
  _DayWithOtherLimits(double kcal)
    : super(day: _date, calorieGoal: 2000, caloriesTracked: kcal);

  @override
  ({int over, int under}) get kcalLimits => (over: 1000, under: 500);
}

Future<void> _open(
  WidgetTester tester, {
  TrackedDayEntity? day,
  TrackedDayEntity? latest,
  DateTime? today,
  bool kilojoules = false,
}) async {
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(usesKilojoules: kilojoules),
      child: MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: DayRatingInfoButton(
            identifier: 'info',
            trackedDay: day,
            latestTrackedDay: latest,
            date: _date,
            today: today ?? _date,
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.bySemanticsIdentifier('info'));
  await tester.pumpAndSettle();
}

void main() {
  test('a day exactly on a limit does not count, one kcal closer does', () {
    expect(_day(1000).isOnTrack, isFalse);
    expect(_day(1001).isOnTrack, isTrue);
    expect(_day(2499).isOnTrack, isTrue);
    expect(_day(2500).isOnTrack, isFalse);
  });

  test('without calories no goal makes a day count', () {
    for (final goal in [0.0, 800.0, 999.0, 1000.0, 2000.0]) {
      expect(_day(0, goal: goal).isOnTrack, isFalse, reason: '$goal');
    }
    // What deleting the only entry can leave behind.
    expect(_day(0.1 + 0.2 - 0.3, goal: 800).isOnTrack, isFalse);
    expect(_day(1, goal: 800).isOnTrack, isTrue);
  });

  testWidgets('a past day below the goal: figures, rule, no word on today', (
    tester,
  ) async {
    await _open(tester, day: _day(700), today: _dayAfter);

    expect(find.text('Monday, June 15, 2026'), findsOneWidget);
    expect(
      find.text(l10nEn.dayRatingBelow('700 kcal', '1300 kcal', '2000 kcal')),
      findsOneWidget,
    );
    expect(
      find.text(l10nEn.dayRatingInfoRule('1000 kcal', '500 kcal')),
      findsOneWidget,
    );
    expect(find.text(l10nEn.dayRatingNeutralNote), findsOneWidget);
    expect(find.text(l10nEn.dayRatingDayOpen), findsNothing);
  });

  testWidgets('a day above the goal says by how much', (tester) async {
    await _open(tester, day: _day(2700), today: _dayAfter);
    expect(
      find.text(l10nEn.dayRatingAbove('2700 kcal', '700 kcal', '2000 kcal')),
      findsOneWidget,
    );
  });

  testWidgets('a day that counts says so', (tester) async {
    await _open(tester, day: _day(1900), today: _dayAfter);
    expect(
      find.text(l10nEn.dayRatingCounts('1900 kcal', '2000 kcal')),
      findsOneWidget,
    );
  });

  testWidgets('today can still change, counted or not', (tester) async {
    for (final kcal in [300.0, 1900.0]) {
      await _open(tester, day: _day(kcal));
      expect(find.text(l10nEn.dayRatingTodayLabel), findsOneWidget);
      expect(find.text(l10nEn.dayRatingDayOpen), findsOneWidget);
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    }
  });

  testWidgets('a day to come is named and can still change', (tester) async {
    await _open(tester, day: _day(300), today: DateTime(2026, 6, 14));
    expect(find.text('Monday, June 15, 2026'), findsOneWidget);
    expect(find.text(l10nEn.dayRatingDayOpen), findsOneWidget);
  });

  testWidgets('a low goal does not make a day without food "count"', (
    tester,
  ) async {
    await _open(tester, day: _day(0, goal: 800), today: _dayAfter);
    expect(find.text(l10nEn.nothingAddedLabel), findsOneWidget);
    expect(find.textContaining('Counts'), findsNothing);
  });

  // #1641: what the goal of an imported day was is not known.
  testWidgets('a day without a goal is not rated', (tester) async {
    for (final kcal in [100.0, 2000.0]) {
      expect(_day(kcal, goal: 0).isOnTrack, isFalse);
      await _open(tester, day: _day(kcal, goal: 0), today: _dayAfter);
      expect(find.text(l10nEn.diaryNoGoalForDayLabel), findsOneWidget);
      expect(find.textContaining('count: '), findsNothing);
      expect(find.textContaining('Counts: '), findsNothing);
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('nothing logged at all still gives the rule', (tester) async {
    await _open(tester);
    expect(find.text(l10nEn.nothingAddedLabel), findsOneWidget);
    expect(
      find.text(l10nEn.dayRatingInfoRule('1000 kcal', '500 kcal')),
      findsOneWidget,
    );
  });

  testWidgets('the limits in the text are the ones the day is rated by', (
    tester,
  ) async {
    final rule = l10nEn.dayRatingInfoRule('500 kcal', '1000 kcal');

    await _open(tester, day: _DayWithOtherLimits(1400), today: _dayAfter);
    expect(find.text(rule), findsOneWidget);
    expect(
      find.text(l10nEn.dayRatingBelow('1400 kcal', '600 kcal', '2000 kcal')),
      findsOneWidget,
    );

    // Nothing logged today: the limits of the latest day with a row.
    await tester.pumpWidget(const SizedBox());
    await _open(tester, latest: _DayWithOtherLimits(2000));
    expect(find.text(rule), findsOneWidget);
  });

  testWidgets('in kJ every figure is in kJ, and they add up', (tester) async {
    await _open(
      tester,
      day: _day(700.3, goal: 2000.4),
      today: _dayAfter,
      kilojoules: true,
    );
    expect(
      find.text(l10nEn.dayRatingInfoRule('4184 kJ', '2092 kJ')),
      findsOneWidget,
    );
    expect(
      find.text(l10nEn.dayRatingBelow('2930 kJ', '5440 kJ', '8370 kJ')),
      findsOneWidget,
    );
    expect(find.textContaining('kcal'), findsNothing);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await _open(tester, day: _day(700));
    expect(tester.takeException(), isNull);
  });
}
