import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_table_calendar.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../helpers/dst.dart';

/// Swiping on the Diary's day: one day at a time, or not at all.
///
/// A swipe used to be clamped to today in both directions, so on a planned
/// day either swipe landed on today, however far ahead that day was.

class _Config extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _NoIntakes extends Fake implements GetIntakeUsecase {
  @override
  Future<Set<String>> getDayKeysWithIntakes(int offsetTotalMinutes) async => {};
}

class _NoTrackedDays extends Fake implements GetTrackedDayUsecase {
  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async => [];
}

/// Records which days the page asks for; the day view stays on its loading
/// state, which can be swiped like a loaded one.
class _RecordingCalendarDayBloc extends Fake implements CalendarDayBloc {
  final List<DateTime> loadedDays = [];

  @override
  final CalendarDayState state = CalendarDayLoading();

  @override
  Stream<CalendarDayState> get stream => const Stream.empty();

  @override
  void add(CalendarDayEvent event) {
    if (event is LoadCalendarDayEvent) loadedDays.add(event.day);
  }
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

void main() {
  final locator = GetIt.instance;
  late DiaryBloc diaryBloc;
  late _RecordingCalendarDayBloc calendarDayBloc;

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await diaryBloc.close();
    await locator.reset();
  });

  // The day view shows a spinner, so pumpAndSettle would never return.
  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  Future<void> pumpDiary(
    WidgetTester tester, {
    required DateTime today,
    Locale locale = const Locale('en'),
  }) async {
    DayBoundaryCalc.clock = () =>
        DateTime(today.year, today.month, today.day, 12);
    diaryBloc = DiaryBloc(_NoTrackedDays(), _Config(), _NoIntakes());
    calendarDayBloc = _RecordingCalendarDayBloc();
    locator
      ..registerSingleton<DiaryBloc>(diaryBloc)
      ..registerSingleton<CalendarDayBloc>(calendarDayBloc)
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerSingleton<ActivityDetailBloc>(_FakeActivityDetailBloc());
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: const Scaffold(body: DiaryPage()),
      ),
    );
    await pumpFrames(tester);
  }

  DiaryTableCalendar calendar(WidgetTester tester) =>
      tester.widget<DiaryTableCalendar>(find.byType(DiaryTableCalendar));

  TableCalendar<dynamic> table(WidgetTester tester) =>
      tester.widget<TableCalendar<dynamic>>(
        find.byWidgetPredicate((w) => w is TableCalendar),
      );

  /// The calendar spells a tapped day as a UTC midnight, the swipe a local
  /// one; only the date counts here.
  String shownDay(WidgetTester tester) =>
      DateUtils.dateOnly(calendar(tester).selectedDate).toString();

  String dayOf(int year, int month, int day) =>
      DateTime(year, month, day).toString();

  /// Picks a day the way a tap on the calendar does.
  Future<void> pick(WidgetTester tester, DateTime day) async {
    table(tester).onDaySelected!(day, day);
    await pumpFrames(tester);
  }

  Future<void> swipe(WidgetTester tester, double dx) async {
    await tester.fling(
      find.byType(CircularProgressIndicator),
      Offset(dx, 0),
      1500,
    );
    await pumpFrames(tester);
  }

  Future<void> swipeBack(WidgetTester tester) => swipe(tester, 200);
  Future<void> swipeForward(WidgetTester tester) => swipe(tester, -200);

  final today = DateTime(2026, 6, 10);

  /// Neither the shown day nor the loaded one may change.
  Future<void> expectBlocked(
    WidgetTester tester,
    Future<void> Function(WidgetTester) swipe,
  ) async {
    final day = calendar(tester).selectedDate;
    final loads = calendarDayBloc.loadedDays.length;
    await swipe(tester);
    expect(calendar(tester).selectedDate, day);
    expect(calendarDayBloc.loadedDays.length, loads);
  }

  testWidgets('back from a planned day goes one day back at a time', (
    tester,
  ) async {
    await pumpDiary(tester, today: today);
    await pick(tester, DateTime.utc(2026, 6, 13));

    for (final day in [12, 11, 10, 9]) {
      await swipeBack(tester);
      expect(shownDay(tester), dayOf(2026, 6, day));
      expect(calendarDayBloc.loadedDays.last, DateTime(2026, 6, day));
    }
  });

  testWidgets('the future-date message is not queued once per swipe', (
    tester,
  ) async {
    const message = 'You are editing a future date';
    await pumpDiary(tester, today: today);
    await pick(tester, DateTime.utc(2026, 6, 14));
    for (var i = 0; i < 4; i++) {
      await swipeBack(tester);
    }
    expect(shownDay(tester), dayOf(2026, 6, 10));

    // One message's time on screen, with its way in and out.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(message), findsNothing);
  });

  testWidgets('forward on a planned day stays on it', (tester) async {
    await pumpDiary(tester, today: today);
    await pick(tester, DateTime.utc(2026, 6, 13));

    await expectBlocked(tester, swipeForward);
  });

  testWidgets('forward from tomorrow stays on tomorrow', (tester) async {
    await pumpDiary(tester, today: today);
    await pick(tester, DateTime.utc(2026, 6, 11));

    await expectBlocked(tester, swipeForward);
  });

  testWidgets('back from tomorrow is today, no longer a picked day', (
    tester,
  ) async {
    await pumpDiary(tester, today: today);
    await pick(tester, DateTime.utc(2026, 6, 11));
    expect(find.byTooltip('Go to today'), findsOneWidget);

    await swipeBack(tester);

    expect(shownDay(tester), dayOf(2026, 6, 10));
    expect(find.byTooltip('Go to today'), findsNothing);
  });

  testWidgets('today: forward is blocked, back is yesterday', (tester) async {
    await pumpDiary(tester, today: today);

    await expectBlocked(tester, swipeForward);
    await swipeBack(tester);

    expect(shownDay(tester), dayOf(2026, 6, 9));
  });

  testWidgets('a past day moves one day either way', (tester) async {
    await pumpDiary(tester, today: today);
    await pick(tester, DateTime.utc(2026, 6, 1));

    await swipeBack(tester);
    expect(shownDay(tester), dayOf(2026, 5, 31));

    await swipeForward(tester);
    expect(shownDay(tester), dayOf(2026, 6, 1));

    await pick(tester, DateTime.utc(2026, 6, 9));
    await swipeForward(tester);
    expect(shownDay(tester), dayOf(2026, 6, 10));
  });

  testWidgets('the first day of the calendar: no further back', (tester) async {
    await pumpDiary(tester, today: today);
    final first = table(tester).firstDay;
    await pick(tester, DateTime.utc(first.year, first.month, first.day + 1));

    await swipeBack(tester);
    expect(shownDay(tester), dayOf(first.year, first.month, first.day));

    await expectBlocked(tester, swipeBack);
    await swipeForward(tester);
    expect(shownDay(tester), dayOf(first.year, first.month, first.day + 1));
  });

  testWidgets('the last day of the calendar: back one day, not forward', (
    tester,
  ) async {
    await pumpDiary(tester, today: today);
    final last = table(tester).lastDay;
    await pick(tester, last);

    await expectBlocked(tester, swipeForward);
    await swipeBack(tester);
    expect(shownDay(tester), dayOf(last.year, last.month, last.day - 1));
  });

  testWidgets('right-to-left: a swipe to the left is still forward', (
    tester,
  ) async {
    await pumpDiary(tester, today: today, locale: const Locale('ar'));
    expect(
      Directionality.of(tester.element(find.byType(DiaryTableCalendar))),
      TextDirection.rtl,
    );
    await pick(tester, DateTime.utc(2026, 6, 5));

    await swipeForward(tester);
    expect(shownDay(tester), dayOf(2026, 6, 6));

    await swipeBack(tester);
    expect(shownDay(tester), dayOf(2026, 6, 5));
  });

  // These need a zone that changes its clocks: `just test_dst`.
  group('across a clock change', () {
    final springForward = DateTime(2026, 3, 29);
    final fallBack = DateTime(2026, 10, 25);

    for (final (name, change, hours) in [
      ('spring-forward', springForward, 23),
      ('fall-back', fallBack, 25),
    ]) {
      testWidgets('$name: no day is skipped or shown twice', (tester) async {
        await pumpDiary(
          tester,
          today: DateTime(change.year, change.month, change.day - 1),
        );
        // Planned: the day after the change, then back over it.
        await pick(
          tester,
          DateTime.utc(change.year, change.month, change.day + 1),
        );
        for (final offset in [0, -1, -2]) {
          await swipeBack(tester);
          expect(
            shownDay(tester),
            dayOf(change.year, change.month, change.day + offset),
          );
        }
      }, skip: skipUnlessDayHas(change, hours, name) != null);

      testWidgets('$name: past days, both ways', (tester) async {
        await pumpDiary(
          tester,
          today: DateTime(change.year, change.month, change.day + 1),
        );
        for (final offset in [0, -1]) {
          await swipeBack(tester);
          expect(
            shownDay(tester),
            dayOf(change.year, change.month, change.day + offset),
          );
        }
        for (final offset in [0, 1]) {
          await swipeForward(tester);
          expect(
            shownDay(tester),
            dayOf(change.year, change.month, change.day + offset),
          );
        }
        await expectBlocked(tester, swipeForward);
      }, skip: skipUnlessDayHas(change, hours, name) != null);
    }

    // Five years of 24-hour days back from 2025-10-25 end at 23:00 on
    // 2020-10-25: the calendar's first day is still that whole day.
    testWidgets('the first day is reached when the clocks differ', (
      tester,
    ) async {
      await pumpDiary(tester, today: DateTime(2025, 10, 25));
      expect(table(tester).firstDay, DateTime.utc(2020, 10, 25));
      await pick(tester, DateTime.utc(2020, 10, 26));

      await swipeBack(tester);
      expect(shownDay(tester), dayOf(2020, 10, 25));
      await expectBlocked(tester, swipeBack);
    }, skip: skipUnlessDayHas(DateTime(2020, 10, 25), 25, 'fall-back') != null);
  });
}
