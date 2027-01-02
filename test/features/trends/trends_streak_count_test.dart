import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/test_l10n.dart';

// The streak card from the stored days to the number shown: the real bloc and
// the real page, for every range. `just test_dst` runs this file in a zone
// with clock changes.

final _today = DateTime(2026, 6, 15);

DateTime _ago(int days, {DateTime? from}) {
  final end = from ?? _today;
  return DateTime(end.year, end.month, end.day - days);
}

TrackedDayEntity _day(DateTime day, double kcal, {double goal = 2000}) =>
    TrackedDayEntity(day: day, calorieGoal: goal, caloriesTracked: kcal);

/// On track on every day from [first] to [last] days ago.
List<TrackedDayEntity> _run(int first, int last, {DateTime? from}) => [
  for (var i = first; i >= last; i--) _day(_ago(i, from: from), 2000),
];

class _TrackedDays extends Fake implements GetTrackedDayUsecase {
  final List<TrackedDayEntity> days;
  _TrackedDays(this.days);

  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async => [
    for (final d in days)
      if (!d.day.isBefore(start) && !d.day.isAfter(end)) d,
  ];
}

class _Config extends Fake implements GetConfigUsecase {
  final int dayStartOffsetHours;
  final bool streakRestDays;
  _Config(this.dayStartOffsetHours, this.streakRestDays);

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    dayStartOffsetHours: dayStartOffsetHours,
    streakRestDays: streakRestDays,
  );
}

class _User extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _Water extends Fake implements GetWaterIntakeUsecase {
  final List<WaterIntakeEntity> entries;
  _Water(this.entries);

  @override
  Future<List<WaterIntakeEntity>> getAllEntries() async => entries;
}

class _Weight extends Fake implements GetWeightLogUsecase {
  @override
  Future<List<WeightLogEntity>> getAllEntries() async => [];
}

Future<void> _pump(
  WidgetTester tester,
  List<TrackedDayEntity> days, {
  DateTime? now,
  int dayStartOffsetHours = 0,
  List<WaterIntakeEntity> water = const [],
  bool restDays = false,
}) async {
  final clock = now ?? _today.add(const Duration(hours: 12));
  DayBoundaryCalc.clock = () => clock;
  locator.registerLazySingleton<TrendsBloc>(
    () => TrendsBloc(
      _TrackedDays(days),
      _Weight(),
      _User(),
      _Config(dayStartOffsetHours, restDays),
      _Water(water),
    ),
  );
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(usesKilojoules: false),
      child: const MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(body: TrendsPage()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectStreak(
  WidgetTester tester,
  int current, {
  required int best,
  bool todayOpen = false,
  String? reason,
}) {
  final caption = find.text(l10nEn.trendsDayStreakLabel);
  final column = find.ancestor(of: caption, matching: find.byType(Column));
  final number = tester.widget<Text>(
    find.descendant(of: column.first, matching: find.byType(Text)).first,
  );
  expect(number.data, '$current', reason: reason);
  expect(
    find.text('${l10nEn.trendsBestStreakLabel} $best'),
    findsOneWidget,
    reason: reason,
  );
  expect(
    tester.widget<Text>(caption).semanticsLabel,
    todayOpen ? contains(l10nEn.trendsStreakTodayOpenLabel) : isNull,
    reason: reason,
  );
}

void main() {
  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await locator.reset();
  });

  group('a calorie goal below the lower limit', () {
    testWidgets('a day without food does not count, and breaks the streak', (
      tester,
    ) async {
      await _pump(tester, [
        _day(_ago(4), 700, goal: 800),
        _day(_ago(3), 700, goal: 800),
        _day(_ago(2), 0, goal: 800),
        _day(_ago(1), 700, goal: 800),
        _day(_ago(0), 700, goal: 800),
      ]);
      _expectStreak(tester, 2, best: 2);
    });

    testWidgets('today does not count before anything is logged', (
      tester,
    ) async {
      await _pump(tester, [
        _day(_ago(1), 700, goal: 800),
        _day(_ago(0), 0, goal: 800),
      ]);
      _expectStreak(tester, 1, best: 1, todayOpen: true);
    });

    testWidgets('a day with only an activity does not count', (tester) async {
      // The activity makes the row and adds its 150 kcal to the goal.
      await _pump(tester, [
        _day(_ago(1), 0, goal: 950),
        _day(_ago(0), 700, goal: 800),
      ]);
      _expectStreak(tester, 1, best: 1);
    });

    testWidgets('a day whose food was deleted again does not count', (
      tester,
    ) async {
      // Taking an entry back out can stop just short of zero.
      await _pump(tester, [
        _day(_ago(1), 0.1 + 0.2 - 0.3, goal: 800),
        _day(_ago(0), 700, goal: 800),
      ]);
      _expectStreak(tester, 1, best: 1);
    });

    testWidgets('a little food still counts', (tester) async {
      await _pump(tester, [
        _day(_ago(1), 50, goal: 800),
        _day(_ago(0), 700, goal: 800),
      ]);
      _expectStreak(tester, 2, best: 2);
    });
  });

  testWidgets('a day with only water does not count', (tester) async {
    // Water has its own log and makes no row for the day.
    await _pump(
      tester,
      [_day(_ago(2), 2000), _day(_ago(0), 2000)],
      water: [
        WaterIntakeEntity(
          id: 'water',
          dateTime: _ago(1).add(const Duration(hours: 9)),
          amountMl: 2000,
        ),
      ],
    );
    _expectStreak(tester, 1, best: 1);
  });

  testWidgets('every range shows the same streak, however long', (
    tester,
  ) async {
    await _pump(tester, _run(119, 0));
    for (final range in ['1W', '1M', '3M', '6M', '1Y', l10nEn.allItemsLabel]) {
      await tester.tap(find.text(range));
      await tester.pumpAndSettle();
      _expectStreak(tester, 120, best: 120, reason: range);
    }
  });

  testWidgets('a gap outside the range ends the streak', (tester) async {
    await _pump(tester, [..._run(60, 21), ..._run(19, 0)]);
    for (final range in ['1W', '1M', '3M', '6M', '1Y', l10nEn.allItemsLabel]) {
      await tester.tap(find.text(range));
      await tester.pumpAndSettle();
      _expectStreak(tester, 20, best: 40, reason: range);
    }
  });

  testWidgets('an off-track day outside the range ends the streak', (
    tester,
  ) async {
    await _pump(tester, [
      _day(_ago(11), 2000),
      _day(_ago(10), 2600),
      ..._run(9, 0),
    ]);
    _expectStreak(tester, 10, best: 10);
  });

  testWidgets('a long streak stays, greyed out, while today is open', (
    tester,
  ) async {
    await _pump(tester, _run(20, 1));
    _expectStreak(tester, 20, best: 20, todayOpen: true);
  });

  testWidgets('older days do not reach the charts\' day count', (tester) async {
    await _pump(tester, _run(119, 0));
    final state = locator<TrendsBloc>().state as TrendsLoaded;
    expect(state.days, hasLength(7));
    expect(state.windowDays, 7);
  });

  testWidgets('ends on the logical today with a changed day start', (
    tester,
  ) async {
    // 02:00 on the 16th is still the 15th when the day starts at 04:00.
    await _pump(
      tester,
      _run(14, 0),
      now: DateTime(2026, 6, 16, 2),
      dayStartOffsetHours: 4,
    );
    _expectStreak(tester, 15, best: 15);
  });

  testWidgets('is open again once the changed day start has passed', (
    tester,
  ) async {
    await _pump(
      tester,
      _run(14, 0),
      now: DateTime(2026, 6, 16, 4),
      dayStartOffsetHours: 4,
    );
    _expectStreak(tester, 15, best: 15, todayOpen: true);
  });

  group('rest days (#533)', () {
    final missedTheTenth = [..._run(14, 6), ..._run(4, 0)];
    String saved(int count) => l10nEn.trendsRestDaysSavedLabel(count);
    final june10 = l10nEn.trendsLastRestDayLabel('Jun 10, 2026');

    testWidgets('off, a missed day ends the streak and nothing is said about '
        'rest days', (tester) async {
      await _pump(tester, missedTheTenth);
      _expectStreak(tester, 5, best: 9);
      expect(find.textContaining('est day'), findsNothing);

      await tester.tap(find.bySemanticsIdentifier('trends-streak-info'));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.dayRatingInfoTitle), findsOneWidget);
      expect(find.textContaining('est day'), findsNothing);
    });

    testWidgets('on, the missed day is named as a rest day and not counted', (
      tester,
    ) async {
      await _pump(tester, missedTheTenth, restDays: true);
      for (final range in [
        '1W',
        '1M',
        '3M',
        '6M',
        '1Y',
        l10nEn.allItemsLabel,
      ]) {
        await tester.tap(find.text(range));
        await tester.pumpAndSettle();
        _expectStreak(tester, 14, best: 14, reason: range);
        expect(find.text(saved(1)), findsOneWidget);
        expect(find.text(june10), findsOneWidget);
      }

      await tester.tap(find.bySemanticsIdentifier('trends-streak-info'));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.dayRatingRestDays(7, 2)), findsOneWidget);
    });

    testWidgets('rest days outside the range count as those inside it', (
      tester,
    ) async {
      // Without food 300, 100 and 4 days ago.
      await _pump(tester, [
        ..._run(400, 301),
        ..._run(299, 101),
        ..._run(99, 5),
        ..._run(3, 0),
      ], restDays: true);
      for (final range in [
        '1W',
        '1M',
        '3M',
        '6M',
        '1Y',
        l10nEn.allItemsLabel,
      ]) {
        await tester.tap(find.text(range));
        await tester.pumpAndSettle();
        _expectStreak(tester, 398, best: 398, reason: range);
        expect(find.text(saved(1)), findsOneWidget, reason: range);
        expect(
          find.text(l10nEn.trendsLastRestDayLabel('Jun 11, 2026')),
          findsOneWidget,
          reason: range,
        );
      }
    });

    testWidgets('today, not logged yet, uses none', (tester) async {
      await _pump(tester, _run(14, 1), restDays: true);
      _expectStreak(tester, 14, best: 14, todayOpen: true);
      expect(find.text(saved(2)), findsOneWidget);
      expect(find.textContaining('Last rest day'), findsNothing);
    });

    testWidgets('a day is over at the changed day start, not at midnight', (
      tester,
    ) async {
      // The 15th has no food. It ends at 04:00 on the 16th.
      await _pump(
        tester,
        _run(7, 1),
        now: DateTime(2026, 6, 16, 3, 59),
        dayStartOffsetHours: 4,
        restDays: true,
      );
      _expectStreak(tester, 7, best: 7, todayOpen: true);
      expect(find.text(saved(1)), findsOneWidget);

      DayBoundaryCalc.clock = () => DateTime(2026, 6, 16, 4);
      locator<TrendsBloc>().add(const RefreshTrendsEvent());
      await tester.pumpAndSettle();
      _expectStreak(tester, 7, best: 7, todayOpen: true);
      expect(find.text(saved(0)), findsOneWidget);
      expect(
        find.text(l10nEn.trendsLastRestDayLabel('Jun 15, 2026')),
        findsOneWidget,
      );
    });

    testWidgets('the card fits a small phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await _pump(tester, missedTheTenth, restDays: true);

      expect(tester.takeException(), isNull);
      expect(find.text(june10), findsOneWidget);
    });
  });

  // Europe/Berlin springs forward on 2026-03-29 and falls back on 2026-10-25.
  // The change lies inside the range, right before it, and well before it.
  for (final change in [DateTime(2026, 3, 29), DateTime(2026, 10, 25)]) {
    for (final daysAfter in [0, 1, 7, 12]) {
      testWidgets('counts each day once, $daysAfter days after the clock '
          'change of ${change.month}/${change.day}', (tester) async {
        final today = DateTime(
          change.year,
          change.month,
          change.day + daysAfter,
        );
        await _pump(
          tester,
          _run(24, 0, from: today),
          now: DateTime(today.year, today.month, today.day, 12),
        );
        _expectStreak(tester, 25, best: 25);
      });
    }
  }
}
