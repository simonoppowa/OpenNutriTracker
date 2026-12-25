import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/trends_chart.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/trends_chart_order_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/fake_reload_blocs.dart';
import '../../../../helpers/test_l10n.dart';

class _FakeConfig extends Fake implements GetConfigUsecase, AddConfigUsecase {
  _FakeConfig(this.log);

  final List<String> log;
  List<TrendsChart> order = TrendsChart.values;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    trendsChartOrder: order,
  );

  @override
  Future<void> setConfigTrendsChartOrder(List<TrendsChart> value) async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    order = value;
    log.add('saved');
  }
}

void main() {
  late List<String> log;
  late _FakeConfig config;

  setUp(() {
    log = [];
    config = _FakeConfig(log);
    locator.registerSingleton<GetConfigUsecase>(config);
    locator.registerSingleton<AddConfigUsecase>(config);
    ReloadRecorder(log).register();
  });

  tearDown(() async => locator.reset());

  Future<void> pump(WidgetTester tester, {double textScale = 1}) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const TrendsChartOrderScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder button(TrendsChart chart, String direction) =>
      find.bySemanticsIdentifier('trends-chart-order-${chart.name}-$direction');

  List<String> titles(WidgetTester tester) => [
    for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
      (tile.title! as Text).data!,
  ];

  testWidgets('lists the charts in the saved order', (tester) async {
    config.order = const [
      TrendsChart.weight,
      TrendsChart.water,
      TrendsChart.calories,
      TrendsChart.macros,
    ];
    await pump(tester);

    expect(titles(tester), [
      l10nEn.weightHistoryWeightLabel,
      l10nEn.trendsWaterLabel,
      l10nEn.trendsCaloriesLabel,
      l10nEn.trendsDailyAverageLabel,
    ]);
  });

  testWidgets('the arrows move weight to the top, saved before Trends '
      'reloads', (tester) async {
    await pump(tester);

    // Three quick taps, none waiting for the save before it.
    for (var i = 0; i < 3; i++) {
      await tester.tap(button(TrendsChart.weight, 'up'));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    const expected = [
      TrendsChart.weight,
      TrendsChart.calories,
      TrendsChart.macros,
      TrendsChart.water,
    ];
    expect(config.order, expected);
    expect(titles(tester).first, l10nEn.weightHistoryWeightLabel);
    expect(log.where((e) => e == 'saved'), hasLength(3));
    expect(log.first, 'saved');
    expect(log.last, 'RefreshTrendsEvent');

    await tester.tap(button(TrendsChart.weight, 'down'));
    await tester.pumpAndSettle();
    expect(config.order.take(2), [TrendsChart.calories, TrendsChart.weight]);
  });

  testWidgets('a second tap before the screen redraws goes no further than '
      'the top', (tester) async {
    await pump(tester);

    await tester.tap(button(TrendsChart.macros, 'up'));
    await tester.tap(button(TrendsChart.macros, 'up'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(config.order, const [
      TrendsChart.macros,
      TrendsChart.calories,
      TrendsChart.water,
      TrendsChart.weight,
    ]);
    expect(log.where((e) => e == 'saved'), hasLength(1));
  });

  testWidgets('the first chart has no way up and the last none down', (
    tester,
  ) async {
    await pump(tester);

    VoidCallback? onPressed(TrendsChart chart, String direction) => tester
        .widget<IconButton>(
          find.descendant(
            of: button(chart, direction),
            matching: find.byType(IconButton),
          ),
        )
        .onPressed;
    expect(onPressed(TrendsChart.calories, 'up'), isNull);
    expect(onPressed(TrendsChart.calories, 'down'), isNotNull);
    expect(onPressed(TrendsChart.weight, 'up'), isNotNull);
    expect(onPressed(TrendsChart.weight, 'down'), isNull);
  });

  testWidgets('a screen reader hears each place, which chart a button moves '
      'and where it went', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);

    final weight = l10nEn.weightHistoryWeightLabel;
    expect(find.bySemanticsLabel('$weight, 4 of 4'), findsOneWidget);
    expect(find.byTooltip('Move $weight up'), findsOneWidget);

    await tester.tap(button(TrendsChart.weight, 'up'));
    await tester.pumpAndSettle();
    expect(tester.takeAnnouncements().single.message, '$weight, 3 of 4');
    expect(find.bySemanticsLabel('$weight, 3 of 4'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('fits a narrow phone at a large font', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, textScale: 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a large font wraps a chart name instead of cutting it off', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, textScale: 2);

    final name = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text(l10nEn.trendsDailyAverageLabel),
        matching: find.byType(RichText),
      ),
    );
    expect(name.didExceedMaxLines, isFalse);
  });
}
