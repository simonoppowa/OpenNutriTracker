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
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

// #549: while today's goal isn't met yet, the streak card shows the run up to
// yesterday, greyed out, instead of zero.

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

  /// Shows [days], as a reload after logging would.
  void show(List<TrackedDayEntity> days) => emit(_loaded(days));

  @override
  void add(TrendsEvent event) {}
}

const _goalKcal = 2000.0;

TrendsLoaded _loaded(List<TrackedDayEntity> days) => TrendsLoaded(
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

/// The day [daysAgo] calendar days back, with [kcal] eaten of [_goalKcal].
TrackedDayEntity _day(int daysAgo, double kcal) {
  final now = DateTime.now();
  return TrackedDayEntity(
    day: DateTime(now.year, now.month, now.day - daysAgo),
    calorieGoal: _goalKcal,
    caloriesTracked: kcal,
  );
}

Future<_SeededTrendsBloc> _pump(
  WidgetTester tester,
  List<TrackedDayEntity> days,
) async {
  final bloc = _SeededTrendsBloc(_loaded(days));
  locator.registerSingleton<TrendsBloc>(bloc);
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(usesKilojoules: false),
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
  return bloc;
}

/// The streak card's number sits right above its "day streak" caption.
Text _streakNumber(WidgetTester tester) {
  final column = find
      .ancestor(of: find.text('day streak'), matching: find.byType(Column))
      .first;
  return tester.widget<Text>(
    find.descendant(of: column, matching: find.byType(Text)).first,
  );
}

Color? _flameColor(WidgetTester tester) =>
    tester.widget<Icon>(find.byIcon(Icons.local_fire_department_rounded)).color;

/// What a screen reader says for the card, which merges into one node.
String _spoken(WidgetTester tester) =>
    tester.getSemantics(find.text('day streak')).label;

void main() {
  tearDown(() async => locator.reset());

  final muted = AppPalette.light.textMuted;

  void expectCounted(WidgetTester tester, String number) {
    expect(_streakNumber(tester).data, number);
    expect(_streakNumber(tester).style?.color, isNot(muted));
    expect(_flameColor(tester), isNot(muted));
    expect(_spoken(tester), startsWith('$number\nday streak\n'));
  }

  void expectOpen(WidgetTester tester, String number) {
    expect(_streakNumber(tester).data, number);
    expect(_streakNumber(tester).style?.color, muted);
    expect(_flameColor(tester), muted);
    expect(
      _spoken(tester),
      startsWith('$number\nday streak, today not counted yet\n'),
    );
  }

  testWidgets('nothing logged today: yesterday\'s streak, greyed out', (
    tester,
  ) async {
    await _pump(tester, [_day(3, 1900), _day(2, 2100), _day(1, 2000)]);
    expectOpen(tester, '3');
    expect(find.text('best 3'), findsOneWidget);
  });

  testWidgets('today joins the streak while its goal is met, and leaves it '
      'when it is missed again', (tester) async {
    final past = [_day(2, 2100), _day(1, 2000)];
    // 1000 kcal or more under the goal: not met yet.
    final bloc = await _pump(tester, [...past, _day(0, 400)]);
    expectOpen(tester, '2');

    bloc.show([...past, _day(0, 1800)]);
    await tester.pumpAndSettle();
    expectCounted(tester, '3');

    // 500 kcal or more over: missed.
    bloc.show([...past, _day(0, 2600)]);
    await tester.pumpAndSettle();
    expectOpen(tester, '2');
  });

  testWidgets('no streak yesterday stays a plain 0', (tester) async {
    await _pump(tester, [_day(3, 2000), _day(2, 2000), _day(1, 400)]);
    expectCounted(tester, '0');
    expect(find.text('best 2'), findsOneWidget);
  });

  testWidgets('no tracked day at all stays a plain 0', (tester) async {
    await _pump(tester, const []);
    expectCounted(tester, '0');
  });
}
