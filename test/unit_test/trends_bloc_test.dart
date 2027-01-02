import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_trackers_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';

/// Records the (start, end) ranges it is asked for so the bloc's date-window
/// arithmetic can be asserted, and returns a canned list. The bloc calls this
/// for the selected window, then for the prior week, then for every day before
/// the window, so [rangeCalls] holds them in order.
class _FakeGetTrackedDayUsecase implements GetTrackedDayUsecase {
  final List<({DateTime start, DateTime end})> rangeCalls = [];
  List<TrackedDayEntity> result = [];
  bool throws = false;

  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async {
    rangeCalls.add((start: start, end: end));
    if (throws) throw Exception('boom');
    return result;
  }

  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async => null;
}

/// The bloc pulls the full weight history (getAllEntries) and windows it in
/// the UI, mirroring the weight-history screen.
class _FakeGetWeightLogUsecase implements GetWeightLogUsecase {
  List<WeightLogEntity> result = [];
  int getAllCalls = 0;

  @override
  Future<List<WeightLogEntity>> getAllEntries() async {
    getAllCalls++;
    return List.of(result);
  }

  @override
  Future<List<WeightLogEntity>> getEntriesInRange(
    DateTime start,
    DateTime end,
  ) async =>
      List.of(result);
}

class _FakeGetUserUsecase implements GetUserUsecase {
  double? targetWeightKg;

  @override
  Future<UserEntity> getUserData() async => UserEntity(
        birthday: DateTime(1990, 1, 1),
        heightCM: 175,
        weightKG: 75,
        gender: UserGenderEntity.female,
        goal: UserWeightGoalEntity.maintainWeight,
        pal: UserPALEntity.active,
        targetWeightKg: targetWeightKg,
      );

  @override
  Future<bool> hasUserData() async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

class _FakeGetConfigUsecase implements GetConfigUsecase {
  bool usesImperialUnits = false;
  int dayStartOffsetHours = 0;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
        true,
        true,
        false,
        AppThemeEntity.system,
        usesImperialUnits: usesImperialUnits,
        dayStartOffsetHours: dayStartOffsetHours,
        bodyWeightUnit:
            usesImperialUnits ? BodyWeightUnit.lb : BodyWeightUnit.kg,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

class _FakeGetWaterIntakeUsecase implements GetWaterIntakeUsecase {
  List<WaterIntakeEntity> result = [];

  @override
  Future<List<WaterIntakeEntity>> getAllEntries() async => result;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

class _FakeGetCustomTrackersUsecase extends Fake
    implements GetCustomTrackersUsecase {
  List<CustomTrackerCountsEntity> result = [];

  @override
  Future<List<CustomTrackerCountsEntity>> getDayCounts() async => result;
}

WeightLogEntity _wl(DateTime date, double kg) =>
    WeightLogEntity(date: date, weightKg: kg);

/// Hours in the local calendar day that starts at [day]'s midnight: 24
/// normally, 25 on a fall-back day, 23 on a spring-forward day.
int _hoursIn(DateTime day) =>
    DateTime(day.year, day.month, day.day + 1).difference(day).inHours;

/// The DST groups need a zone with both transitions; `just test` runs in the
/// process zone (UTC on CI), where they skip, and `just test_dst` reruns this
/// file under Europe/Berlin, which fell back on 2025-10-26 and springs
/// forward on 2026-03-29.
final String? _skipWithoutDst =
    _hoursIn(DateTime(2025, 10, 26)) == 25 &&
        _hoursIn(DateTime(2026, 3, 29)) == 23
    ? null
    : 'no DST transitions in zone ${DateTime(2026, 1, 1).timeZoneName}; '
          'run `just test_dst` (TZ=Europe/Berlin)';

void main() {
  // The bloc anchors every window on midnight-today; mirror that here so the
  // expected ranges line up with what the bloc computes.
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  // The bloc ends ranges at the close of the day so a time-stamped tracked
  // day (today's) isn't excluded.
  final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);
  final endOfPriorWeek =
      DateTime(now.year, now.month, now.day - 7, 23, 59, 59);
  // Windows are counted in calendar days, so a DST change inside one does
  // not move its start (#1207).
  DateTime daysBack(int n) => DateTime(today.year, today.month, today.day - n);

  group('TrendsBloc', () {
    late _FakeGetTrackedDayUsecase trackedDay;
    late _FakeGetWeightLogUsecase weightLog;
    late _FakeGetUserUsecase user;
    late _FakeGetConfigUsecase config;
    late _FakeGetWaterIntakeUsecase water;
    late _FakeGetCustomTrackersUsecase trackers;
    late TrendsBloc bloc;

    setUp(() {
      trackers = _FakeGetCustomTrackersUsecase();
      trackedDay = _FakeGetTrackedDayUsecase();
      weightLog = _FakeGetWeightLogUsecase();
      user = _FakeGetUserUsecase();
      config = _FakeGetConfigUsecase();
      water = _FakeGetWaterIntakeUsecase();
      bloc = TrendsBloc(
        trackedDay,
        weightLog,
        user,
        config,
        water,
        getCustomTrackersUsecase: trackers,
      );
    });

    tearDown(() async {
      await bloc.close();
    });

    Future<List<TrendsState>> load(TrendsEvent event) async {
      final emitted = <TrendsState>[];
      final sub = bloc.stream.listen(emitted.add);
      bloc.add(event);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sub.cancel();
      return emitted;
    }

    test('initial state is TrendsInitial', () {
      expect(bloc.state, isA<TrendsInitial>());
    });

    test('default load emits Loading then Loaded with rangeDays 7', () async {
      final emitted = await load(const LoadTrendsEvent());
      expect(emitted.map((s) => s.runtimeType), [TrendsLoading, TrendsLoaded]);
      expect((emitted.last as TrendsLoaded).rangeDays, 7);
    });

    test('RefreshTrendsEvent reloads with the range the user last picked '
        '(#1359)', () async {
      await load(const LoadTrendsEvent(rangeDays: 30));
      trackedDay.rangeCalls.clear();

      final emitted = await load(const RefreshTrendsEvent());

      expect(emitted.map((s) => s.runtimeType), [TrendsLoading, TrendsLoaded]);
      expect((emitted.last as TrendsLoaded).rangeDays, 30);
      expect(
        trackedDay.rangeCalls.first.start,
        daysBack(29),
      );
    });

    test('"All" reaches back to the first entry on a custom tracker (#1304)',
        () async {
      CustomTrackerCountsEntity counts(String id, Map<String, int> days) =>
          CustomTrackerCountsEntity(
            tracker: CustomTrackerEntity(
              id: id,
              name: id,
              icon: CustomTrackerIcon.cup,
              createdAt: DateTime(2026),
            ),
            countByDay: days,
          );
      String key(int back) => DayBoundaryCalc.dayKeyOf(daysBack(back), 0);
      trackers.result = [
        counts('tea', {key(3): 1}),
        counts('coffee', {key(0): 2, key(200): 1}),
        counts('water', {}),
      ];

      final all =
          (await load(const LoadTrendsEvent(rangeDays: 0))).last
              as TrendsLoaded;
      expect(all.windowDays, 201);
      expect(all.customTrackers, trackers.result);

      final week = (await load(const LoadTrendsEvent())).last as TrendsLoaded;
      expect(week.windowDays, 7);

      trackers.result = [];
      final without =
          (await load(const LoadTrendsEvent(rangeDays: 0))).last
              as TrendsLoaded;
      expect(without.windowDays, 30);
      expect(without.customTrackers, isEmpty);
    });

    test('RefreshTrendsEvent before the first load does nothing', () async {
      final emitted = await load(const RefreshTrendsEvent());

      expect(emitted, isEmpty);
      expect(trackedDay.rangeCalls, isEmpty);
    });

    test('7-day window spans today-6..today, prior week today-13..today-7',
        () async {
      await load(const LoadTrendsEvent());
      // First call is the selected window, second is the prior week.
      expect(trackedDay.rangeCalls.first.start, daysBack(6));
      expect(trackedDay.rangeCalls.first.end, endOfToday);
      expect(trackedDay.rangeCalls[1].start, daysBack(13));
      expect(trackedDay.rangeCalls[1].end, endOfPriorWeek);
    });

    test('a 90-day window pulls 90 days of calories', () async {
      final emitted = await load(const LoadTrendsEvent(rangeDays: 90));
      expect((emitted.last as TrendsLoaded).rangeDays, 90);
      expect(trackedDay.rangeCalls.first.start, daysBack(89));
    });

    test('every range also brings all the days before it, for the streak',
        () async {
      // "All" (0) loads ten years.
      for (final range in [7, 30, 90, 0]) {
        trackedDay.rangeCalls.clear();
        final before = daysBack(range == 0 ? 3650 : range);
        trackedDay.result = [
          TrackedDayEntity(
              day: before, calorieGoal: 2000, caloriesTracked: 2000),
        ];

        final emitted = await load(LoadTrendsEvent(rangeDays: range));

        final asked = trackedDay.rangeCalls.last;
        expect(asked.start, DateTime(1));
        expect(asked.end,
            DateTime(before.year, before.month, before.day, 23, 59, 59));
        expect((emitted.last as TrendsLoaded).daysBeforeWindow.single.day,
            before);
      }
    });

    test('weight uses the full history, not a windowed range', () async {
      await load(const LoadTrendsEvent());
      expect(weightLog.getAllCalls, 1);
    });

    test('weight entries are sorted ascending by date', () async {
      weightLog.result = [
        _wl(today.subtract(const Duration(days: 1)), 70),
        _wl(today.subtract(const Duration(days: 3)), 72),
        _wl(today.subtract(const Duration(days: 2)), 71),
      ];
      final emitted = await load(const LoadTrendsEvent());
      final dates = (emitted.last as TrendsLoaded).weight.map((e) => e.date);
      expect(
        dates.toList(),
        [
          today.subtract(const Duration(days: 3)),
          today.subtract(const Duration(days: 2)),
          today.subtract(const Duration(days: 1)),
        ],
      );
    });

    test('carries the units and target weight through to the loaded state',
        () async {
      config.usesImperialUnits = true;
      user.targetWeightKg = 68;
      final emitted = await load(const LoadTrendsEvent());
      final loaded = emitted.last as TrendsLoaded;
      expect(loaded.bodyWeightUnit, BodyWeightUnit.lb);
      expect(loaded.targetWeightKg, 68);
    });

    test('a fixed range sets windowDays equal to the chip', () async {
      final emitted = await load(const LoadTrendsEvent(rangeDays: 30));
      expect((emitted.last as TrendsLoaded).windowDays, 30);
    });

    test('the "All" range (0) spans back to the earliest data', () async {
      // Earliest signal is a weight reading 50 calendar days ago. Built with
      // the y/m/d constructor like the app's write sites, not with a
      // Duration: this reads the real clock, and 50 * 24 hours back from a
      // midnight after a spring-forward is 23:00 on the 51st day, which the
      // bloc's calendar-day count (#1207) would report as 52.
      weightLog.result = [
        _wl(DateTime(today.year, today.month, today.day - 50), 80),
      ];
      final emitted = await load(const LoadTrendsEvent(rangeDays: 0));
      final loaded = emitted.last as TrendsLoaded;
      expect(loaded.rangeDays, 0); // the selector still shows "All"
      expect(loaded.windowDays, 51); // 50 days back, inclusive of today
    });

    test('"All" starts at the first entry, not a padded floor', () async {
      // Only a few days of history: the window is the exact span, so the
      // charts begin at the first entry instead of showing blank days before.
      weightLog.result = [
        _wl(DateTime(today.year, today.month, today.day - 5), 80),
      ];
      final emitted = await load(const LoadTrendsEvent(rangeDays: 0));
      expect((emitted.last as TrendsLoaded).windowDays, 6); // not floored to 30
    });

    test('"All" with no data falls back to a 30-day window', () async {
      final emitted = await load(const LoadTrendsEvent(rangeDays: 0));
      expect((emitted.last as TrendsLoaded).windowDays, 30);
    });

    test('a failing data source surfaces TrendsFailed', () async {
      trackedDay.throws = true;
      final emitted = await load(const LoadTrendsEvent());
      expect(emitted.map((s) => s.runtimeType), [TrendsLoading, TrendsFailed]);
    });

    // #139: with the day starting at 04:00, 02:00 on Tuesday the 15th is
    // still Monday the 14th in the Diary, and so it is here.
    group('with a day-start offset', () {
      setUp(() {
        DayBoundaryCalc.clock = () => DateTime(2026, 9, 15, 2);
        config.dayStartOffsetHours = 4;
      });
      tearDown(() => DayBoundaryCalc.clock = DateTime.now);

      test('the ranges end on the logical today', () async {
        final emitted = await load(const LoadTrendsEvent());
        expect(trackedDay.rangeCalls.first, (
          start: DateTime(2026, 9, 8),
          end: DateTime(2026, 9, 14, 23, 59, 59),
        ));
        expect(trackedDay.rangeCalls[1], (
          start: DateTime(2026, 9, 1),
          end: DateTime(2026, 9, 7, 23, 59, 59),
        ));
        final loaded = emitted.last as TrendsLoaded;
        expect(loaded.dayStartMinutes, 240);
        expect(loaded.logicalToday, DateTime(2026, 9, 14));
      });

      test('water is filed under its logical day, as Home counts it',
          () async {
        water.result = [
          WaterIntakeEntity(
            id: 'late',
            dateTime: DateTime(2026, 9, 15, 2),
            amountMl: 300,
          ),
          WaterIntakeEntity(
            id: 'evening',
            dateTime: DateTime(2026, 9, 14, 20),
            amountMl: 200,
          ),
        ];
        final emitted = await load(const LoadTrendsEvent());
        expect(
          (emitted.last as TrendsLoaded).waterByDay,
          {DateTime(2026, 9, 14): 500},
        );
      });

      test('"All" counts its span to the logical today', () async {
        weightLog.result = [_wl(DateTime(2026, 9, 9), 80)];
        final emitted = await load(const LoadTrendsEvent(rangeDays: 0));
        // The 9th to the 14th, inclusive; the wall clock would say 7.
        expect((emitted.last as TrendsLoaded).windowDays, 6);
      });
    });

    test('windows count calendar days across a clock change', () async {
      // Most of Europe falls back on 25 October 2026, so the window ending
      // on 1 November holds one 25-hour day.
      DayBoundaryCalc.clock = () => DateTime(2026, 11, 1, 9);
      addTearDown(() => DayBoundaryCalc.clock = DateTime.now);
      await load(const LoadTrendsEvent());
      expect(trackedDay.rangeCalls[0].start, DateTime(2026, 10, 26));
      expect(trackedDay.rangeCalls[1].start, DateTime(2026, 10, 19));
      expect(trackedDay.rangeCalls[2].end, DateTime(2026, 10, 25, 23, 59, 59));
      await load(const LoadTrendsEvent(rangeDays: 90));
      expect(trackedDay.rangeCalls[3].start, DateTime(2026, 8, 4));
    });
  });

  // #1224: the tracked-day fetches start at calendar midnight. Each pinned
  // today puts its transition inside both the 30-day window and the prior
  // week, so `today.subtract(Duration(days: n))` would start the fetch at
  // 01:00 (fall-back: an entry stamped before 01:00 drops out) or at 23:00
  // the evening before (spring-forward: a day too many).
  final pinned = {
    'a fall-back': (
      clock: DateTime(2025, 11, 5, 9),
      windowStart: DateTime(2025, 10, 7),
      priorWeekStart: DateTime(2025, 10, 23),
    ),
    'a spring-forward': (
      clock: DateTime(2026, 4, 5, 9),
      windowStart: DateTime(2026, 3, 7),
      priorWeekStart: DateTime(2026, 3, 23),
    ),
  };
  for (final MapEntry(key: name, value: p) in pinned.entries) {
    group('TrendsBloc across $name', () {
      late _FakeGetTrackedDayUsecase trackedDay;
      late TrendsBloc bloc;
      final today = DateTime(p.clock.year, p.clock.month, p.clock.day);

      setUp(() {
        DayBoundaryCalc.clock = () => p.clock;
        trackedDay = _FakeGetTrackedDayUsecase();
        bloc = TrendsBloc(
          trackedDay,
          _FakeGetWeightLogUsecase(),
          _FakeGetUserUsecase(),
          _FakeGetConfigUsecase(),
          _FakeGetWaterIntakeUsecase(),
        );
      });

      tearDown(() async {
        DayBoundaryCalc.clock = DateTime.now;
        await bloc.close();
      });

      Future<TrendsState> load(int rangeDays) async {
        bloc.add(LoadTrendsEvent(rangeDays: rangeDays));
        return bloc.stream.firstWhere((s) => s is! TrendsLoading);
      }

      test(
        'the window and prior-week fetches start at calendar midnight',
        () async {
          await load(30);
          expect(trackedDay.rangeCalls.first.start, p.windowStart);
          expect(
            trackedDay.rangeCalls.first.end,
            DateTime(today.year, today.month, today.day, 23, 59, 59),
          );
          expect(trackedDay.rangeCalls[1].start, p.priorWeekStart);
          expect(
            trackedDay.rangeCalls[1].end,
            DateTime(today.year, today.month, today.day - 7, 23, 59, 59),
          );
        },
      );

      test('a one-day range fetches today from midnight', () async {
        await load(1);
        expect(trackedDay.rangeCalls.first.start, today);
      });

      test('"All" with no data starts 3650 calendar days back', () async {
        final state = await load(0) as TrendsLoaded;
        expect(state.windowDays, 30);
        expect(
          trackedDay.rangeCalls.first.start,
          DateTime(today.year, today.month, today.day - 3649),
        );
      });
    }, skip: _skipWithoutDst);
  }
}
