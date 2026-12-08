import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:provider/provider.dart';

import '../../helpers/book_pose_harness.dart';
import '../../helpers/test_l10n.dart';

class _FakeGetTrackedDayUsecase extends Fake implements GetTrackedDayUsecase {}

class _FakeGetWeightLogUsecase extends Fake implements GetWeightLogUsecase {}

class _FakeGetUserUsecase extends Fake implements GetUserUsecase {}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {}

class _FakeGetWaterIntakeUsecase extends Fake
    implements GetWaterIntakeUsecase {}

/// A TrendsBloc pinned to one loaded state.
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

TrendsLoaded _loaded() {
  final now = DateTime.now();
  DateTime day(int daysAgo) => DateTime(now.year, now.month, now.day - daysAgo);
  return TrendsLoaded(
    rangeDays: 30,
    windowDays: 30,
    days: [
      for (var i = 0; i < 10; i++)
        TrackedDayEntity(
          day: day(i),
          calorieGoal: 2000,
          caloriesTracked: 1800,
          carbsGoal: 250,
          carbsTracked: 200,
          fatGoal: 70,
          fatTracked: 60,
          proteinGoal: 120,
          proteinTracked: 100,
        ),
    ],
    priorWeek: const [],
    weight: [
      WeightLogEntity(date: day(0), weightKg: 80),
      WeightLogEntity(date: day(10), weightKg: 81),
      WeightLogEntity(date: day(20), weightKg: 82),
    ],
    bodyWeightUnit: BodyWeightUnit.kg,
    targetWeightKg: 75,
    waterByDay: {day(0): 1500, day(1): 2000},
    waterGoalMl: 2000,
  );
}

void main() {
  setUp(() {
    locator.registerSingleton<TrendsBloc>(_SeededTrendsBloc(_loaded()));
  });

  tearDown(() async => locator.reset());

  testWidgets('book pose: streak, range, energy and macros beside water and '
      'weight, none of it on the fold', (tester) async {
    final layout = await pumpInBookPose(
      tester,
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: const TrendsPage(),
      ),
      push: false,
    );

    final page = find.byType(TrendsPage);
    expect(find.byType(ListView), findsNWidgets(2));
    for (final label in [
      l10nEn.trendsDayStreakLabel,
      l10nEn.trendsCaloriesLabel,
      l10nEn.trendsDailyAverageLabel,
    ]) {
      expect(tester.getRect(find.text(label)).right, lessThan(bookFold.left));
    }
    expect(
      tester.getRect(find.bySemanticsIdentifier('trends-range-selector')).right,
      lessThan(bookFold.left),
    );
    for (final label in [
      l10nEn.trendsWaterLabel,
      l10nEn.weightHistoryWeightLabel,
    ]) {
      expect(
        tester.getRect(find.text(label)).left,
        greaterThanOrEqualTo(bookFold.right),
      );
    }
    expect(
      tester.getRect(find.byTooltip(l10nEn.weightHistoryAddEntry)).left,
      greaterThanOrEqualTo(bookFold.right),
    );
    expectClearOfFold(tester, page);

    // Without the fold it is one list again.
    layout.value = DeviceLayout.compact;
    await tester.pumpAndSettle();
    expect(find.byType(ListView), findsOneWidget);
  });
}
