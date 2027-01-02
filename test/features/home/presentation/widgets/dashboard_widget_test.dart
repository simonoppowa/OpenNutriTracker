import 'package:animated_flip_counter/animated_flip_counter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/kcal_goal_breakdown_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_breakdown_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/progress_ring.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/home/presentation/screens/nutrient_contributions_screen.dart';
import 'package:opennutritracker/features/home/presentation/widgets/dashboard_widget.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/kcal_goal_info_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../fixture/user_entity_fixtures.dart';
import '../../../../helpers/test_l10n.dart';
import '../../../../fixture/intake_entity_fixtures.dart';

class _FakeBreakdownUsecase extends Fake implements GetKcalGoalBreakdownUsecase {
  final KcalGoalBreakdownEntity breakdown;

  _FakeBreakdownUsecase(this.breakdown);

  @override
  Future<KcalGoalBreakdownEntity> getBreakdown() async => breakdown;
}

Widget _wrap(Widget child, {EnergyUnit unit = EnergyUnit.kcal}) {
  return ChangeNotifierProvider(
    create: (_) => EnergyUnitProvider(energyUnit: unit),
    child: MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  setUp(() {
    // The gauge navigates to KcalGoalInfoScreen, which pulls its usecase
    // from the locator when none is injected.
    locator.registerSingleton<GetKcalGoalBreakdownUsecase>(
      _FakeBreakdownUsecase(KcalGoalBreakdownEntity.compute(
        user: UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
        totalKcalActivities: 0,
      )),
    );
  });

  tearDown(() {
    GetIt.instance.reset();
  });

  DashboardWidget dashboardWidget({
    required double totalKcalLeft,
    int? kcalTargetWeekday,
    bool isKcalTargetForDate = false,
    List<IntakeEntity> intakes = const [],
  }) {
    return DashboardWidget(
      totalKcalSupplied: 2800,
      totalKcalBurned: 200,
      totalKcalDaily: 2500,
      totalKcalLeft: totalKcalLeft,
      totalCarbsIntake: 100,
      totalFatsIntake: 30,
      totalProteinsIntake: 60,
      totalCarbsGoal: 375,
      totalFatsGoal: 69,
      totalProteinsGoal: 93,
      kcalTargetWeekday: kcalTargetWeekday,
      isKcalTargetForDate: isKcalTargetForDate,
      intakes: intakes,
    );
  }

  testWidgets('the figures are in Wh when the app is (#1716)', (tester) async {
    // 300 kcal = 348.7 Wh, 2800 kcal = 3254.2 Wh, 200 kcal = 232.4 Wh.
    for (final (left, label) in [
      (300.0, l10nEn.energyLeftLabel),
      (-300.0, l10nEn.energyTooMuchLabel),
    ]) {
      await tester.pumpWidget(
        _wrap(dashboardWidget(totalKcalLeft: left), unit: EnergyUnit.wh),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AnimatedFlipCounter>(find.byType(AnimatedFlipCounter).first)
            .value,
        349,
      );
      expect(find.text('Wh $label'), findsOneWidget);
      expect(find.textContaining('3254'), findsOneWidget);
      expect(find.textContaining('232'), findsOneWidget);
      expect(find.textContaining('kcal'), findsNothing);
    }
  });

  testWidgets('names the weekday when the goal is its own target (#749)', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        dashboardWidget(
          totalKcalLeft: 300,
          kcalTargetWeekday: DateTime.wednesday,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Target for Wednesday'), findsOneWidget);

    await tester.pumpWidget(
      _wrap(dashboardWidget(totalKcalLeft: 300, isKcalTargetForDate: true)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Target for today'), findsOneWidget);

    await tester.pumpWidget(_wrap(dashboardWidget(totalKcalLeft: 300)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Target for'), findsNothing);
  });

  testWidgets(
    'kcal gauge uses the error color when intake exceeds the daily goal',
    (tester) async {
      await tester.pumpWidget(_wrap(dashboardWidget(totalKcalLeft: -300)));
      await tester.pumpAndSettle();

      final gauge = tester.widget<ProgressRing>(
        find.byType(ProgressRing),
      );

      expect(gauge.progressColor, ThemeData().colorScheme.error);
    },
  );

  testWidgets(
    'kcal gauge exposes a semantic tap action that opens the goal screen '
    '(regression: excludeSemantics stripped the GestureDetector tap, so '
    'screen readers announced a button that could not be activated)',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      await tester.binding.setSurfaceSize(const Size(500, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_wrap(dashboardWidget(totalKcalLeft: 1900)));
      await tester.pumpAndSettle();

      final gauge = tester.widget<ProgressRing>(
        find.byType(ProgressRing),
      );
      expect(gauge.progressColor, ThemeData().colorScheme.primary);

      final gaugeFinder = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.identifier == 'home-kcal-gauge',
      );
      expect(gaugeFinder, findsOneWidget);

      final node = tester.getSemantics(gaugeFinder);
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
        reason: 'excludeSemantics drops the GestureDetector\'s tap action, '
            'so the Semantics node must register its own onTap',
      );

      // Activate the node the way TalkBack/VoiceOver do — via the semantic
      // action, not a pointer tap.
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await tester.pumpAndSettle();

      expect(find.byType(KcalGoalInfoScreen), findsOneWidget);

      semanticsHandle.dispose();
    },
  );

  Finder goalInfoLink() => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        widget.properties.identifier == 'home-kcal-goal-info',
  );

  testWidgets(
    'a visible "how your goal is calculated" link opens the goal screen '
    '(#1308: the gauge tap alone was not discoverable)',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_wrap(dashboardWidget(totalKcalLeft: 1900)));
      await tester.pumpAndSettle();

      expect(goalInfoLink(), findsOneWidget);
      final label = find.descendant(
        of: goalInfoLink(),
        matching: find.text(l10nEn.settingsKcalGoalInfoLabel),
      );
      expect(label, findsOneWidget);

      await tester.tap(label);
      await tester.pumpAndSettle();

      expect(find.byType(KcalGoalInfoScreen), findsOneWidget);
    },
  );

  testWidgets(
    'the goal link does not overflow at text scale 2.0 on a narrow phone',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      // The flip counter in the gauge already overflows at this scale on
      // develop; that is a separate problem. Collect layout errors and
      // fail only on ones that don't come from it.
      final errors = <FlutterErrorDetails>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = previousOnError);

      await tester.pumpWidget(_wrap(dashboardWidget(totalKcalLeft: 1900)));
      await tester.pumpAndSettle();
      FlutterError.onError = previousOnError;

      expect(goalInfoLink(), findsOneWidget);
      final unrelated = errors.where(
        (details) => !details.toString().contains('animated_flip_counter'),
      );
      expect(unrelated.map((details) => details.toString()), isEmpty);
      final label = find.descendant(
        of: goalInfoLink(),
        matching: find.text(l10nEn.settingsKcalGoalInfoLabel),
      );
      expect(tester.getRect(label).right, lessThanOrEqualTo(320));
      expect(tester.getRect(label).left, greaterThanOrEqualTo(0));
    },
  );

  testWidgets('at twice the font size the macro tiles stack, uncut', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _wrap(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 2000),
            textScaler: TextScaler.linear(2),
          ),
          child: dashboardWidget(totalKcalLeft: 0),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final carbs = tester.getTopLeft(find.text('carbs'));
    final protein = tester.getTopLeft(find.text('protein'));
    expect(protein.dy, greaterThan(carbs.dy));
    // "100/375 g" stays on one line rather than breaking mid-number.
    final value = tester.renderObject<RenderParagraph>(find.text('100/375 g'));
    final oneLine = value.getFullHeightForCaret(const TextPosition(offset: 0));
    expect(value.size.height, lessThan(oneLine * 1.5));
  });

  testWidgets(
    'tapping a macro tile lists the foods its total came from (#1266)',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_wrap(dashboardWidget(
        totalKcalLeft: 1900,
        intakes: [
          intakeOf('Oats', 80, protein100: 13, carbs100: 60),
          intakeOf('Chicken breast', 150, protein100: 23),
          intakeOf('Apple', 150, carbs100: 12),
        ],
      )));
      await tester.pumpAndSettle();

      await tester.tap(find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.identifier == 'home-macro-protein',
      ));
      await tester.pumpAndSettle();

      expect(find.byType(NutrientContributionsScreen), findsOneWidget);
      expect(find.text('60 of 93 g'), findsOneWidget);
      expect(find.text("Today's protein"), findsOneWidget);
      expect(find.text('Apple'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Chicken breast')).dy,
        lessThan(tester.getTopLeft(find.text('Oats')).dy),
      );
      expect(find.text('35 g'), findsOneWidget);
    },
  );
}
