import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/logged_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/trends_chart.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_logged_days_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/period_balance_card.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/test_l10n.dart';
import '../../helpers/trends_tiles.dart';

// #531: the Trends page draws its charts in the saved order.

class _FakeConfig extends Fake implements GetConfigUsecase {
  List<TrendsChart> order = TrendsChart.values;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    trendsChartOrder: order,
  );
}

class _FakeUser extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _NoTrackedDays extends Fake implements GetTrackedDayUsecase {
  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async => [];
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getAllEntries() async => [];
}

class _NoWeight extends Fake implements GetWeightLogUsecase {
  @override
  Future<List<WeightLogEntity>> getAllEntries() async => [];
}

class _NoLoggedDays extends Fake implements GetLoggedDaysUsecase {
  @override
  Future<Map<String, LoggedDayEntity>> getLoggedDays(int offset) async => {};
}

void main() {
  tearDown(() async => locator.reset());

  testWidgets('default order first, then the new one after a refresh', (
    tester,
  ) async {
    // The list is lazy; a tall surface builds every card.
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final config = _FakeConfig();
    final bloc = TrendsBloc(
      _NoTrackedDays(),
      _NoWeight(),
      _FakeUser(),
      config,
      _NoWater(),
      getLoggedDaysUsecase: _NoLoggedDays(),
    );
    addTearDown(bloc.close);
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
    await tester.pumpAndSettle();

    final headings = {
      TrendsChart.calories: l10nEn.trendsCaloriesLabel,
      TrendsChart.macros: l10nEn.trendsMacrosLabel,
      TrendsChart.water: l10nEn.trendsWaterLabel,
      TrendsChart.weight: l10nEn.weightHistoryWeightLabel,
    };
    // Two tiles a row here: by row, then from left to right.
    List<TrendsChart> shown() {
      double place(TrendsChart c) {
        final corner = tester.getTopLeft(trendsTile(c.name));
        expect(
          find.descendant(
            of: trendsTile(c.name),
            matching: find.text(headings[c]!),
          ),
          findsOneWidget,
        );
        return corner.dy * 1000 + corner.dx;
      }

      return List.of(TrendsChart.values)
        ..sort((a, b) => place(a).compareTo(place(b)));
    }

    expect(shown(), TrendsChart.values);

    config.order = const [
      TrendsChart.weight,
      TrendsChart.macros,
      TrendsChart.calories,
      TrendsChart.water,
    ];
    bloc.add(const RefreshTrendsEvent());
    await tester.pumpAndSettle();
    expect(shown(), config.order);

    // The period's sums (#1507) stay right above the calories chart.
    await openTrendsTile(tester, 'calories');
    expect(
      tester.getRect(find.byType(PeriodBalanceCard)).bottom,
      lessThan(
        tester
            .getTopLeft(
              find
                  .descendant(
                    of: find.byType(ListView),
                    matching: find.text(l10nEn.trendsCaloriesLabel),
                  )
                  .last,
            )
            .dy,
      ),
    );
  });
}
