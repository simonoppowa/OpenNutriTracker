import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/widgets/low_kcal_warning_card.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/onboarding_targets_entity.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_targets_page_body.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/test_l10n.dart';

void main() {
  OnboardingTargetsEntity? targets;
  late ValueNotifier<int> blockedTaps;

  setUp(() {
    targets = null;
    blockedTaps = ValueNotifier(0);
  });

  Future<void> pump(
    WidgetTester tester, {
    EnergyUnit unit = EnergyUnit.kcal,
    OnboardingTargetsEntity? initial,
    double textScale = 1,
  }) async {
    targets = initial;
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(energyUnit: unit),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: OnboardingTargetsPageBody(
                setPageContent: (value) => targets = value,
                initialTargets: initial,
                showErrorsSignal: blockedTaps,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String name) => find.descendant(
    of: find.bySemanticsIdentifier('onboarding-targets-$name'),
    matching: find.byType(TextField),
  );

  Future<void> type(WidgetTester tester, String name, String text) async {
    await tester.enterText(field(name), text);
    await tester.pumpAndSettle();
  }

  final kcalError = find.text(
    l10nEn.onboardingTargetsKcalError('500', '10000', 'kcal'),
  );
  final macrosError = find.text(l10nEn.onboardingTargetsMacrosError(1000));

  for (final (text, kcal) in [
    ('500', 500.0),
    ('10000', 10000.0),
    ('1,900', 1900.0),
    ('1.900', 1900.0),
    ('1900.4', 1900.0),
  ]) {
    testWidgets('"$text" is a goal of $kcal kcal', (tester) async {
      await pump(tester);
      await type(tester, 'kcal', text);
      expect(targets?.kcal, kcal);
      expect(targets?.macros, isNull);
    });
  }

  for (final text in ['499', '10001', '0', '.', '1,900.5', '']) {
    testWidgets('"$text" is no goal', (tester) async {
      await pump(tester, initial: const OnboardingTargetsEntity(kcal: 1900));
      await type(tester, 'kcal', text);
      expect(targets, isNull);
      // Not while it is being typed.
      expect(kcalError, findsNothing);

      blockedTaps.value++;
      await tester.pumpAndSettle();
      expect(kcalError, findsOneWidget);
    });
  }

  testWidgets('leaving the field shows what is wrong with it', (tester) async {
    await pump(tester);
    await type(tester, 'kcal', '19');
    await tester.tap(field('carbs'));
    await tester.pumpAndSettle();
    expect(kcalError, findsOneWidget);
  });

  for (final (unit, typed, label, unitLabel, min, max) in [
    (EnergyUnit.kJ, '8368', l10nEn.settingsKjGoalLabel, 'kJ', '2092', '41840'),
    (EnergyUnit.wh, '2324', l10nEn.settingsWhGoalLabel, 'Wh', '581', '11622'),
  ]) {
    testWidgets('$unitLabel is stored in kcal, and an untouched goal '
        'exactly', (tester) async {
      await pump(tester, unit: unit);
      expect(find.text(label), findsOneWidget);
      await type(tester, 'kcal', typed);
      expect(targets!.kcal, closeTo(2000, 0.5));

      await tester.pumpWidget(const SizedBox());
      await pump(
        tester,
        unit: unit,
        initial: const OnboardingTargetsEntity(kcal: 1901),
      );
      await type(tester, 'carbs', '200');
      await type(tester, 'protein', '100');
      await type(tester, 'fat', '50');
      expect(targets!.kcal, 1901);
    });

    testWidgets('the limits the error names in $unitLabel are goals', (
      tester,
    ) async {
      await pump(tester, unit: unit);
      for (final outside in [int.parse(min) - 1, int.parse(max) + 1]) {
        await type(tester, 'kcal', '$outside');
        blockedTaps.value++;
        await tester.pumpAndSettle();
        expect(targets, isNull);
        expect(
          find.text(l10nEn.onboardingTargetsKcalError(min, max, unitLabel)),
          findsOneWidget,
        );
      }
      await type(tester, 'kcal', min);
      expect(targets?.kcal, 500);
      await type(tester, 'kcal', max);
      expect(targets?.kcal, 10000);
    });
  }

  testWidgets('a goal below the recommended minimum warns but is allowed', (
    tester,
  ) async {
    await pump(tester);
    await type(tester, 'kcal', '1199');
    expect(find.byType(LowKcalWarningCard), findsOneWidget);
    expect(targets?.kcal, 1199);

    await type(tester, 'kcal', '1200');
    expect(find.byType(LowKcalWarningCard), findsNothing);
  });

  testWidgets('some of the macros are not enough', (tester) async {
    await pump(tester);
    await type(tester, 'kcal', '1900');
    await type(tester, 'carbs', '200');
    await type(tester, 'protein', '140');
    expect(targets, isNull);
    expect(macrosError, findsNothing);

    await tester.tap(field('kcal'));
    await tester.pumpAndSettle();
    expect(macrosError, findsOneWidget);

    await type(tester, 'fat', '0');
    expect(targets?.macros, (carbs: 200.0, protein: 140.0, fat: 0.0));
    expect(macrosError, findsNothing);
    expect(
      find.text(l10nEn.macroGoalGramsEnergySum('1360', '1900', 'kcal')),
      findsOneWidget,
    );

    for (final name in ['carbs', 'protein', 'fat']) {
      await type(tester, name, '');
    }
    expect(targets?.kcal, 1900);
    expect(targets?.macros, isNull);
  });

  testWidgets('macros above the limit or all zero are refused', (tester) async {
    await pump(tester);
    await type(tester, 'kcal', '1900');
    await type(tester, 'carbs', '1001');
    await type(tester, 'protein', '100');
    await type(tester, 'fat', '50');
    blockedTaps.value++;
    await tester.pumpAndSettle();
    expect(targets, isNull);
    expect(macrosError, findsOneWidget);

    for (final name in ['carbs', 'protein', 'fat']) {
      await type(tester, name, '0');
    }
    expect(targets, isNull);
    expect(find.text(l10nEn.macroGoalGramsAllZero), findsOneWidget);
  });

  testWidgets('fits a narrow screen at 300% text size', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, textScale: 3);
    await type(tester, 'kcal', '1000');
    expect(tester.takeException(), isNull);
  });
}
