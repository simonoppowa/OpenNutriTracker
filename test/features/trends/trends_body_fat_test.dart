import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/body_fat_card.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/test_l10n.dart';
import '../../helpers/trends_tiles.dart';

class _NoTrackedDays extends Fake implements GetTrackedDayUsecase {
  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async => [];
}

class _NoWeight extends Fake implements GetWeightLogUsecase {
  @override
  Future<List<WeightLogEntity>> getAllEntries() async => [];
}

class _User extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _Config extends Fake implements GetConfigUsecase {
  final int dayStartOffsetHours;
  final double? bodyFatTarget;

  _Config({this.dayStartOffsetHours = 0, this.bodyFatTarget});

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    dayStartOffsetHours: dayStartOffsetHours,
    bodyFatTargetPercent: bodyFatTarget,
  );
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getAllEntries() async => [];
}

class _BodyFat extends Fake implements GetBodyFatLogUsecase {
  List<BodyFatLogEntity> entries = [];

  @override
  Future<List<BodyFatLogEntity>> getAllEntries() async => entries;
}

BodyFatLogEntity _reading(int daysAgo, double percent) {
  final now = DateTime.now();
  return BodyFatLogEntity(
    day: DateTime(now.year, now.month, now.day - daysAgo),
    percent: percent,
  );
}

/// Body fat on the Trends page (#1287).
void main() {
  late _BodyFat bodyFat;

  setUp(() => bodyFat = _BodyFat());

  tearDown(() async => locator.reset());

  // Built inside each test, so its streams run on that test's clock.
  TrendsBloc buildBloc({int dayStartOffsetHours = 0, double? target}) =>
      TrendsBloc(
        _NoTrackedDays(),
        _NoWeight(),
        _User(),
        _Config(
          dayStartOffsetHours: dayStartOffsetHours,
          bodyFatTarget: target,
        ),
        _NoWater(),
        getBodyFatLogUsecase: bodyFat,
      );

  Future<void> pump(WidgetTester tester) async {
    // The list is lazy; a tall surface builds every card.
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: TrendsPage()),
          routes: {
            NavigationOptions.bodyFatHistoryRoute: (_) =>
                const Text('history opened'),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('without a reading Trends shows nothing about body fat, and '
      'the first one brings its tile and card', (tester) async {
    final bloc = buildBloc();
    locator.registerSingleton<TrendsBloc>(bloc);
    await pump(tester);
    expect(find.text(l10nEn.trendsCaloriesLabel), findsOneWidget);
    expect(trendsTile('body-fat'), findsNothing);
    expect(find.text(l10nEn.bodyFatLabel), findsNothing);

    bodyFat.entries = [_reading(0, 22), _reading(3, 23)];
    bloc.add(const RefreshTrendsEvent());
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: trendsTile('body-fat'), matching: find.text('22%')),
      findsOneWidget,
    );
    await openTrendsTile(tester, 'body-fat');

    final chart = tester.widget<LineChart>(
      find.descendant(
        of: find.byType(BodyFatCard),
        matching: find.byType(LineChart),
      ),
    );
    expect(chart.data.lineBarsData.single.spots, const [
      FlSpot(3, 23),
      FlSpot(6, 22),
    ]);

    await tester.tap(find.bySemanticsIdentifier('trends-body-fat-history'));
    await tester.pumpAndSettle();
    expect(find.text('history opened'), findsOneWidget);
  });

  testWidgets('a target shows on the card, and on its own brings nothing to '
      'Trends', (tester) async {
    final bloc = buildBloc(target: 18);
    locator.registerSingleton<TrendsBloc>(bloc);
    await pump(tester);
    expect(trendsTile('body-fat'), findsNothing);
    expect(find.textContaining('Target'), findsNothing);

    bodyFat.entries = [_reading(0, 22), _reading(3, 23)];
    bloc.add(const RefreshTrendsEvent());
    await tester.pumpAndSettle();
    await openTrendsTile(tester, 'body-fat');

    final card = find.byType(BodyFatCard);
    final chart = tester.widget<LineChart>(
      find.descendant(of: card, matching: find.byType(LineChart)),
    );
    expect(chart.data.extraLinesData.horizontalLines.single.y, 18);
    for (final text in ['Latest reading: 22%', 'Target: 18%']) {
      expect(
        find.descendant(of: card, matching: find.text(text)),
        findsOneWidget,
      );
    }
  });

  // Readings are dated by the wall clock, like weigh-ins, so the chart ends a
  // day past the Diary's today until the day starts (#139).
  testWidgets('the All range keeps the oldest reading before the day start', (
    tester,
  ) async {
    DayBoundaryCalc.clock = () =>
        DateUtils.dateOnly(DateTime.now()).add(const Duration(minutes: 1));
    addTearDown(() => DayBoundaryCalc.clock = DateTime.now);
    bodyFat.entries = [_reading(5, 25), _reading(0, 22)];
    final bloc = buildBloc(dayStartOffsetHours: 4);
    locator.registerSingleton<TrendsBloc>(bloc);
    await pump(tester);
    bloc.add(const LoadTrendsEvent(rangeDays: 0));
    await tester.pumpAndSettle();
    await openTrendsTile(tester, 'body-fat');

    final chart = tester.widget<LineChart>(
      find.descendant(
        of: find.byType(BodyFatCard),
        matching: find.byType(LineChart),
      ),
    );
    expect(chart.data.lineBarsData.single.spots, const [
      FlSpot(0, 25),
      FlSpot(5, 22),
    ]);
  });

  test('the All range reaches back to the oldest reading', () async {
    bodyFat.entries = [_reading(400, 25), _reading(0, 22)];
    final bloc = buildBloc();
    addTearDown(bloc.close);
    bloc.add(const LoadTrendsEvent(rangeDays: 0));
    final loaded = await bloc.stream.firstWhere((s) => s is TrendsLoaded);
    expect((loaded as TrendsLoaded).windowDays, 401);
  });
}
