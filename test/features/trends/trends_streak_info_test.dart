import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/test_l10n.dart';

// #1689: the streak card explains itself in one tap.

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

TrackedDayEntity _day(int daysAgo, double kcal) {
  final now = DateTime.now();
  return TrackedDayEntity(
    day: DateTime(now.year, now.month, now.day - daysAgo),
    calorieGoal: 2000,
    caloriesTracked: kcal,
  );
}

void main() {
  tearDown(() async => locator.reset());

  Future<void> pump(WidgetTester tester, List<TrackedDayEntity> days) async {
    locator.registerSingleton<TrendsBloc>(
      _SeededTrendsBloc(
        TrendsLoaded(
          rangeDays: 7,
          windowDays: 7,
          days: days,
          priorWeek: [_day(8, 2000)],
          weight: const [],
          bodyWeightUnit: BodyWeightUnit.kg,
          targetWeightKg: null,
          waterByDay: const {},
          waterGoalMl: 2000,
        ),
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
    await tester.pump();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.bySemanticsIdentifier('trends-streak-info'));
    await tester.pumpAndSettle();
  }

  testWidgets('explains today, not another day, and points to the Diary', (
    tester,
  ) async {
    await pump(tester, [_day(0, 700), _day(1, 1900)]);
    await open(tester);

    expect(
      find.text(l10nEn.dayRatingBelow('700 kcal', '1300 kcal', '2000 kcal')),
      findsOneWidget,
    );
    expect(find.text(l10nEn.dayRatingTodayOpen), findsOneWidget);
    expect(find.text(l10nEn.dayRatingDiaryHint), findsOneWidget);
  });

  testWidgets('nothing logged today, and nothing at all', (tester) async {
    await pump(tester, [_day(2, 1900), _day(1, 1900)]);
    await open(tester);
    expect(find.text(l10nEn.nothingAddedLabel), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await locator.reset();
    await pump(tester, []);
    await open(tester);
    expect(find.text(l10nEn.nothingAddedLabel), findsOneWidget);
  });

  testWidgets('the card fits a small phone with large text, and the icon '
      'keeps its own tap area', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await pump(tester, [_day(0, 1900), _day(1, 1900)]);
    expect(tester.takeException(), isNull);
    final size = tester
        .getSemantics(find.bySemanticsIdentifier('trends-streak-info'))
        .rect
        .size;
    expect(size.width, inInclusiveRange(40, 56));
    expect(size.height, inInclusiveRange(40, 56));
  });
}
