import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/day_info_widget.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_table_calendar.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// #548: under "gain weight" a day may end further over the calorie goal than
/// under it, and every place that rates a day has to say the same.

class _FakeGetTrackedDayUsecase extends Fake implements GetTrackedDayUsecase {}

class _FakeGetWeightLogUsecase extends Fake implements GetWeightLogUsecase {}

class _FakeGetUserUsecase extends Fake implements GetUserUsecase {}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {}

class _FakeGetWaterIntakeUsecase extends Fake
    implements GetWaterIntakeUsecase {}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeHomeBloc extends Fake implements HomeBloc {}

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

const _goalKcal = 2500.0;
final _theme = buildAppTheme(AppPalette.light);
final _scheme = _theme.colorScheme;

TrackedDayEntity _day(
  UserWeightGoalEntity? goal,
  double difference, {
  DateTime? day,
  double goalKcal = _goalKcal,
}) => TrackedDayEntity(
  day: day ?? DateTime(2026, 8, 20),
  calorieGoal: goalKcal,
  caloriesTracked: goalKcal + difference,
  weightGoal: goal,
);

Widget _app(Widget home) => ChangeNotifierProvider(
  create: (_) => EnergyUnitProvider(),
  child: MaterialApp(
    theme: _theme,
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.supportedLocales,
    locale: const Locale('en'),
    home: Scaffold(body: home),
  ),
);

/// Goal, kcal difference to the calorie goal, whether the day is on track.
final _limits = <(UserWeightGoalEntity?, double, bool)>[
  for (final goal in [
    null, // a day from before the goal was stored
    UserWeightGoalEntity.loseWeight,
    UserWeightGoalEntity.maintainWeight,
  ]) ...[
    (goal, 0, true),
    (goal, 499, true),
    (goal, 500, false),
    (goal, 501, false),
    (goal, -999, true),
    (goal, -1000, false),
    (goal, -1001, false),
  ],
  (UserWeightGoalEntity.gainWeight, 0, true),
  (UserWeightGoalEntity.gainWeight, 999, true),
  (UserWeightGoalEntity.gainWeight, 1000, false),
  (UserWeightGoalEntity.gainWeight, 1001, false),
  (UserWeightGoalEntity.gainWeight, -499, true),
  (UserWeightGoalEntity.gainWeight, -500, false),
  (UserWeightGoalEntity.gainWeight, -501, false),
];

void main() {
  tearDown(() async => locator.reset());

  testWidgets(
    'each goal rates a day at, just below and just above its limits',
    (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      for (final (goal, difference, onTrack) in _limits) {
        final day = _day(goal, difference);
        final reason = '${goal?.name}, $difference kcal';
        expect(
          day.getCalendarDayRatingColor(context),
          onTrack ? _scheme.primary : _scheme.error,
          reason: reason,
        );
        expect(
          day.getRatingDayTextBackgroundColor(context),
          onTrack ? _scheme.secondaryContainer : _scheme.errorContainer,
          reason: reason,
        );
        expect(
          day.getRatingDayTextColor(context),
          onTrack ? _scheme.onSecondaryContainer : _scheme.onErrorContainer,
          reason: reason,
        );
      }

      // A calorie goal of 0 means that the day has no goal (#1641), so it is
      // not rated, whatever was eaten.
      for (final goal in UserWeightGoalEntity.values) {
        for (final tracked in const [0.0, 499.0, 500.0, 1000.0]) {
          final day = _day(goal, tracked, goalKcal: 0);
          final reason = '${goal.name}, $tracked kcal on a goal of 0';
          expect(day.isOnTrack, isFalse, reason: reason);
          expect(
            day.getCalendarDayRatingColor(context),
            _scheme.outline,
            reason: reason,
          );
          expect(
            day.getRatingDayTextBackgroundColor(context),
            _scheme.surfaceContainerHighest,
            reason: reason,
          );
          expect(
            day.getRatingDayTextColor(context),
            _scheme.onSurface,
            reason: reason,
          );
        }
      }
    },
  );

  /// Shows [day] in the calendar, the Diary card and the Trends streak, and
  /// expects all three to rate it [onTrack].
  Future<void> expectEverywhere(
    WidgetTester tester,
    UserWeightGoalEntity? goal,
    double difference, {
    required bool onTrack,
  }) async {
    final reason = '${goal?.name}, $difference kcal';
    locator.registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new);
    locator.registerFactory<HomeBloc>(_FakeHomeBloc.new);

    final day = _day(goal, difference);
    await tester.pumpWidget(
      _app(
        DiaryTableCalendar(
          onDateSelected: (_, _) {},
          calendarDurationDays: const Duration(days: 365),
          focusedDate: DateTime(2026, 8, 24),
          currentDate: DateTime(2026, 8, 24),
          selectedDate: DateTime(2026, 8, 24),
          trackedDaysMap: {day.day.toParsedDay(): day},
          daysWithEntries: {day.day.toParsedDay()},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final dot = tester.widget<Container>(
      find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.constraints == const BoxConstraints.tightFor(width: 5, height: 5),
      ),
    );
    expect(
      (dot.decoration! as BoxDecoration).color,
      onTrack ? _scheme.primary : _scheme.error,
      reason: 'calendar dot, $reason',
    );

    await tester.pumpWidget(
      _app(
        SingleChildScrollView(
          child: DayInfoWidget(
            selectedDay: day.day,
            currentDay: DateTime(2026, 8, 24),
            trackedDayEntity: day,
            userActivities: const [],
            breakfastIntake: const [],
            lunchIntake: const [],
            dinnerIntake: const [],
            snackIntake: const [],
            usesImperialUnits: false,
            showActivityTracking: false,
            onDeleteIntake: (_, _) {},
            onDeleteIntakes: (_, _, _) {},
            onDeleteActivity: (_, _) {},
            onCopyIntake: (_, _, _) {},
            onCopyIntakes: (_, _, _) {},
            onCopyActivity: (_, _) {},
            onCopyActivities: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();
    final expectedFill = onTrack
        ? _scheme.secondaryContainer
        : _scheme.errorContainer;
    expect(
      find.ancestor(
        of: find.textContaining('${_goalKcal.toInt()}'),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              (w.decoration! as BoxDecoration).color == expectedFill,
        ),
      ),
      findsOneWidget,
      reason: 'Diary card, $reason',
    );

    final now = DateTime.now();
    locator.registerSingleton<TrendsBloc>(
      _SeededTrendsBloc(
        TrendsLoaded(
          rangeDays: 7,
          windowDays: 7,
          days: [
            for (var ago = 0; ago < 3; ago++)
              _day(
                goal,
                difference,
                day: DateTime(now.year, now.month, now.day - ago),
              ),
          ],
          priorWeek: const [],
          weight: const [],
          bodyWeightUnit: BodyWeightUnit.kg,
          targetWeightKg: null,
          waterByDay: const {},
          waterGoalMl: 0,
        ),
      ),
    );
    await tester.pumpWidget(_app(const TrendsPage()));
    await tester.pump();
    final l10n = S.of(tester.element(find.byType(TrendsPage)));
    expect(
      find.text('${l10n.trendsBestStreakLabel} ${onTrack ? 3 : 0}'),
      findsOneWidget,
      reason: 'Trends streak, $reason',
    );
  }

  for (final (goal, difference, onTrack) in const [
    (UserWeightGoalEntity.gainWeight, 800.0, true),
    (UserWeightGoalEntity.gainWeight, -800.0, false),
    (UserWeightGoalEntity.loseWeight, 800.0, false),
    (UserWeightGoalEntity.loseWeight, -800.0, true),
    (null, 800.0, false),
    (null, -800.0, true),
  ]) {
    testWidgets(
      'calendar, Diary and Trends agree: ${goal?.name}, $difference kcal',
      (tester) => expectEverywhere(tester, goal, difference, onTrack: onTrack),
    );
  }
}
