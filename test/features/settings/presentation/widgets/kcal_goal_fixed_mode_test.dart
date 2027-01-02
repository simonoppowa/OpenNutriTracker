import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/kcal_adjustment_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../fixture/user_entity_fixtures.dart';
import '../../../../helpers/fake_reload_blocs.dart';
import '../../../../helpers/test_l10n.dart';

var _user = UserEntityFixtures.middleAgedActiveFemaleWantingToLoseWeight;

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  double storedAdjustment = 0;
  double? storedFixedGoal;

  final List<double> savedAdjustments = [];
  final List<double?> savedFixedGoals = [];

  @override
  Future<double> getKcalAdjustment() async => storedAdjustment;

  @override
  Future<double?> getFixedKcalGoal() async => storedFixedGoal;

  @override
  Future<void> setKcalAdjustment(double kcalAdjustment) async {
    savedAdjustments.add(kcalAdjustment);
  }

  @override
  Future<void> setFixedKcalGoal(double? kcal) async {
    savedFixedGoals.add(kcal);
  }

  @override
  Future<DateTime> getCurrentLogicalDay() async => DateTime(2026, 10, 10);

  @override
  Future<void> updateTrackedDay(DateTime day) async {}

  @override
  void add(SettingsEvent event) {}
}

class _FakeProfileBloc extends Fake implements ProfileBloc {
  @override
  Future<UserEntity> getUser() async => _user;
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

/// #671: the goal dialog sets either the calculated goal's offset or a fixed
/// daily goal that replaces the calculation.
void main() {
  late _FakeSettingsBloc settingsBloc;

  setUp(() {
    _user = UserEntityFixtures.middleAgedActiveFemaleWantingToLoseWeight;
    settingsBloc = _FakeSettingsBloc();
    ReloadRecorder().register();
  });

  tearDown(() async => locator.reset());

  Future<void> openDialog(
    WidgetTester tester, {
    EnergyUnit energyUnit = EnergyUnit.kcal,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(energyUnit: energyUnit),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => KcalAdjustmentDialog(
                    settingsBloc: settingsBloc,
                    profileBloc: _FakeProfileBloc(),
                    homeBloc: _FakeHomeBloc(),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> chooseFixed(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.kcalGoalModeFixedLabel));
    await tester.pumpAndSettle();
  }

  Future<void> tapOk(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
  }

  String fieldText(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!.text;

  testWidgets('opens on the calculated goal when no fixed goal is set', (
    tester,
  ) async {
    await openDialog(tester);

    expect(find.byType(Slider), findsOneWidget);
    expect(
      find.bySemanticsIdentifier('kcal-goal-mode'),
      findsOneWidget,
      reason: 'the mode switch has a test handle',
    );

    await tapOk(tester);
    expect(settingsBloc.savedFixedGoals, [null]);
    expect(settingsBloc.savedAdjustments, [0]);
  });

  testWidgets('switching to fixed starts from the calculated goal and saves '
      'the typed value', (tester) async {
    settingsBloc.storedAdjustment = -100;
    await openDialog(tester);

    await chooseFixed(tester);

    expect(find.byType(Slider), findsNothing);
    expect(find.bySemanticsIdentifier('kcal-goal-fixed-input'), findsOneWidget);
    final calculated = CalorieGoalCalc.getTotalKcalGoal(
      _user,
      0,
      kcalUserAdjustment: -100,
    ).round();
    expect(fieldText(tester), '$calculated');

    await tester.enterText(find.byType(TextField), '1660');
    await tapOk(tester);

    expect(settingsBloc.savedFixedGoals, [1660]);
    expect(
      settingsBloc.savedAdjustments,
      [-100],
      reason: 'the offset is kept for when the user switches back',
    );
    expect(find.byType(KcalAdjustmentDialog), findsNothing);
  });

  testWidgets('opens on a stored fixed goal, and switching back to '
      'calculated clears it', (tester) async {
    settingsBloc
      ..storedFixedGoal = 1800
      ..storedAdjustment = 200;
    await openDialog(tester);

    expect(find.byType(Slider), findsNothing);
    expect(fieldText(tester), '1800');

    await tester.tap(find.text(l10nEn.kcalGoalModeCalculatedLabel));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
    expect(fieldText(tester), '200', reason: 'the offset is back');

    await tapOk(tester);

    expect(settingsBloc.savedFixedGoals, [null]);
    expect(settingsBloc.savedAdjustments, [200]);
  });

  testWidgets('an empty field snaps back to the last good value', (
    tester,
  ) async {
    settingsBloc.storedFixedGoal = 1800;
    await openDialog(tester);

    await tester.enterText(find.byType(TextField), '');
    await tapOk(tester);

    expect(settingsBloc.savedFixedGoals, [1800]);
  });

  testWidgets('a lone minus sign snaps back too', (tester) async {
    settingsBloc.storedFixedGoal = 1800;
    await openDialog(tester);

    await tester.enterText(find.byType(TextField), '-');
    await tapOk(tester);

    expect(settingsBloc.savedFixedGoals, [1800]);
  });

  testWidgets('a value below the range is raised to the minimum', (
    tester,
  ) async {
    settingsBloc.storedFixedGoal = 1800;
    await openDialog(tester);

    await tester.enterText(find.byType(TextField), '100');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(fieldText(tester), '${Ranges.minFixedDailyKcalGoal.round()}');

    await tapOk(tester);
    expect(settingsBloc.savedFixedGoals, [Ranges.minFixedDailyKcalGoal]);
  });

  testWidgets('a value above the range is lowered to the maximum', (
    tester,
  ) async {
    settingsBloc.storedFixedGoal = 1800;
    await openDialog(tester);

    await tester.enterText(find.byType(TextField), '99999');
    await tapOk(tester);

    expect(settingsBloc.savedFixedGoals, [Ranges.maxFixedDailyKcalGoal]);
  });

  /// Types [text] one key at a time into an emptied field, so an edit the
  /// field rejects does not take the following keys with it.
  Future<void> typeKeys(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), '');
    for (final key in text.split('')) {
      await tester.enterText(find.byType(TextField), fieldText(tester) + key);
    }
  }

  // PR #1553 review: dropping the point turned 1660.5 into 16605, which was
  // saved as the 10000 kcal maximum.
  for (final (energyUnit, unit) in [
    (EnergyUnit.kcal, 'kcal'),
    (EnergyUnit.kJ, 'kJ'),
    (EnergyUnit.wh, 'Wh'),
  ]) {
    for (final (typed, whole) in [
      ('6660.5', 6661),
      ('6660,5', 6661),
      ('6660.4', 6660),
      ('6660.0', 6660),
      ('6660,0', 6660),
      ('6660.', 6660),
      ('6,660', 6660),
      ('6.660', 6660),
      ('6660 $unit', 6660),
    ]) {
      for (final (how, enter)
          in <(String, Future<void> Function(WidgetTester))>[
            ('pasted', (t) => t.enterText(find.byType(TextField), typed)),
            ('typed key by key', (t) => typeKeys(t, typed)),
          ]) {
        testWidgets('"$typed" $how in $unit saves $whole $unit', (
          tester,
        ) async {
          settingsBloc.storedFixedGoal = 1800;
          await openDialog(tester, energyUnit: energyUnit);

          await enter(tester);
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pump();
          expect(fieldText(tester), '$whole');

          await tapOk(tester);
          expect(
            settingsBloc.savedFixedGoals.single,
            closeTo(energyUnit.toKcal(whole.toDouble()), 1e-9),
          );
        });
      }
    }

    // The last one is the number already shown, retyped.
    for (final text in [
      '',
      '.',
      ',',
      '-',
      '1.2.3',
      '1,660.5',
      switch (energyUnit) {
        EnergyUnit.kcal => '1999',
        EnergyUnit.kJ => '8364',
        EnergyUnit.wh => '2323',
      },
    ]) {
      for (final keyByKey in [false, true]) {
        testWidgets('"$text" ${keyByKey ? 'typed key by key' : 'pasted'} in '
            '$unit keeps the stored goal exactly', (tester) async {
          // 1999 kcal shows as 8364 kJ, which converts back to 1999.04 kcal.
          settingsBloc.storedFixedGoal = 1999;
          await openDialog(tester, energyUnit: energyUnit);

          if (keyByKey) {
            await typeKeys(tester, text);
          } else {
            await tester.enterText(find.byType(TextField), text);
          }
          await tapOk(tester);

          expect(settingsBloc.savedFixedGoals, [1999]);
        });
      }
    }
  }

  // PR #1553 review: stripping the characters between two numbers joined
  // them, so "1600-1800 kcal" was saved as the 10000 kcal maximum.
  for (final (energyUnit, text) in [
    for (final energyUnit in EnergyUnit.values)
      for (final text in [
        '1600-1800',
        '1600-1800 kcal',
        '1600 \u2013 1800 kJ',
        '2000 kcal (8368 kJ)',
        '8368 kJ (2000 kcal)',
        '1660 kcal/d 3',
        '1660/1800',
        '1 660',
        '-1660',
        '1.6e3',
        'about 1660',
        'kcal',
      ])
        (energyUnit, text),
    // The right number in the wrong unit.
    (EnergyUnit.kcal, '8368 kJ'),
    (EnergyUnit.kJ, '2000 kcal'),
    (EnergyUnit.wh, '2000 kcal'),
    (EnergyUnit.kcal, '2324 Wh'),
  ]) {
    testWidgets('"$text" pasted in ${energyUnit.name} is refused', (
      tester,
    ) async {
      settingsBloc.storedFixedGoal = 1999;
      await openDialog(tester, energyUnit: energyUnit);
      final before = fieldText(tester);

      await tester.enterText(find.byType(TextField), text);
      expect(fieldText(tester), before);

      await tapOk(tester);
      expect(settingsBloc.savedFixedGoals, [1999]);
    });
  }

  testWidgets('a screen reader hears what the field is for', (tester) async {
    settingsBloc.storedFixedGoal = 1800;
    await openDialog(tester);

    final node = tester.getSemantics(find.byType(EditableText));
    expect(node.label, contains(l10nEn.fixedKcalGoalLabel));
  });

  testWidgets('fits a narrow screen at 300% text size', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    settingsBloc.storedFixedGoal = 1800;

    await openDialog(tester, textScale: 3);

    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsOneWidget);
  });

  group('in kJ', () {
    testWidgets('shows a stored fixed goal converted to kJ', (tester) async {
      settingsBloc.storedFixedGoal = 2000;
      await openDialog(tester, energyUnit: EnergyUnit.kJ);

      // 2000 kcal × 4.184 = 8368 kJ.
      expect(fieldText(tester), '8368');
      expect(find.text(l10nEn.kjLabel), findsOneWidget);
      expect(find.text(l10nEn.settingsKjGoalLabel), findsOneWidget);
    });

    testWidgets('stores a typed kJ goal in kcal without rounding it', (
      tester,
    ) async {
      settingsBloc.storedFixedGoal = 2000;
      await openDialog(tester, energyUnit: EnergyUnit.kJ);

      await tester.enterText(find.byType(TextField), '7000');
      await tapOk(tester);

      // 7000 kJ / 4.184 = 1673.04 kcal.
      expect(settingsBloc.savedFixedGoals.single, closeTo(7000 / 4.184, 1e-9));
    });

    // Stored as a whole number of kcal, 8500 kJ came back as 8502.
    for (final kj in [6500, 7001, 8500, 9999]) {
      testWidgets('$kj kJ still reads $kj after saving', (tester) async {
        settingsBloc.storedFixedGoal = 2000;
        await openDialog(tester, energyUnit: EnergyUnit.kJ);
        await tester.enterText(find.byType(TextField), '$kj');
        await tapOk(tester);

        final saved = settingsBloc.savedFixedGoals.single!;
        // What Home and the Diary show for the stored goal.
        expect(UnitCalc.kcalToKj(saved).round(), kj);

        settingsBloc.storedFixedGoal = saved;
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(fieldText(tester), '$kj');

        // An untouched field saves exactly what was stored.
        await tapOk(tester);
        expect(settingsBloc.savedFixedGoals.last, saved);
      });
    }

    testWidgets('keeps a stored goal when OK is tapped unedited', (
      tester,
    ) async {
      // 1999 kcal shows as 8364 kJ, which converts back to 1999.04 kcal.
      settingsBloc.storedFixedGoal = 1999;
      await openDialog(tester, energyUnit: EnergyUnit.kJ);

      await tapOk(tester);

      expect(settingsBloc.savedFixedGoals, [1999]);
    });

    // Rounded to whole kcal first, 7423 kJ became 7422.
    for (final adjustment in [-100.0, -99.0, -98.0, -97.0, 0.0, 133.0]) {
      testWidgets('switching to fixed with an offset of $adjustment keeps the '
          'goal Home shows', (tester) async {
        settingsBloc.storedAdjustment = adjustment;
        final goal = CalorieGoalCalc.getTotalKcalGoal(
          _user,
          0,
          kcalUserAdjustment: adjustment,
        );
        final onHome = UnitCalc.kcalToKj(goal).round();
        await openDialog(tester, energyUnit: EnergyUnit.kJ);

        await chooseFixed(tester);
        expect(fieldText(tester), '$onHome');

        await tapOk(tester);
        final saved = settingsBloc.savedFixedGoals.single!;
        expect(UnitCalc.kcalToKj(saved).round(), onHome);
      });
    }

    testWidgets('an offset typed in kJ gives the same goal fixed as '
        'calculated', (tester) async {
      await openDialog(tester, energyUnit: EnergyUnit.kJ);
      // 502 kJ is 119.98 kcal, 500 kJ is 119.5; offsets are kept in whole
      // kcal.
      await tester.enterText(find.byType(TextField), '500');
      await chooseFixed(tester);
      await tapOk(tester);

      expect(settingsBloc.savedAdjustments, [120]);
      expect(
        settingsBloc.savedFixedGoals.single,
        CalorieGoalCalc.getTotalKcalGoal(_user, 0, kcalUserAdjustment: 120),
      );
    });

    testWidgets('clamps to the range in kJ', (tester) async {
      settingsBloc.storedFixedGoal = 2000;
      await openDialog(tester, energyUnit: EnergyUnit.kJ);

      await tester.enterText(find.byType(TextField), '100');
      await tapOk(tester);

      expect(settingsBloc.savedFixedGoals, [Ranges.minFixedDailyKcalGoal]);
    });
  });

  group('without body data (#1754)', () {
    final hint = find.text(
      l10nEn.kcalGoalNeedsBodyDataLabel(l10nEn.youLabel),
    );
    bool canSave(WidgetTester tester) =>
        tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, l10nEn.dialogOKLabel),
            )
            .onPressed !=
        null;

    setUp(() {
      _user = UserEntity.withoutBodyData();
      settingsBloc.storedFixedGoal = 1900;
    });

    testWidgets('the fixed goal can be changed', (tester) async {
      await openDialog(tester);
      expect(fieldText(tester), '1900');
      expect(hint, findsNothing);

      await tester.enterText(find.byType(TextField), '2100');
      await tapOk(tester);

      expect(settingsBloc.savedFixedGoals, [2100]);
    });

    testWidgets('Calculated says what is missing and cannot be saved', (
      tester,
    ) async {
      await openDialog(tester);
      await tester.tap(find.text(l10nEn.kcalGoalModeCalculatedLabel));
      await tester.pumpAndSettle();

      expect(hint, findsOneWidget);
      expect(find.byType(Slider), findsNothing);
      expect(canSave(tester), isFalse);
      await tapOk(tester);
      expect(settingsBloc.savedFixedGoals, isEmpty);

      // Back to Fixed, the goal is still there.
      await chooseFixed(tester);
      expect(fieldText(tester), '1900');
      expect(canSave(tester), isTrue);
    });

    testWidgets('with the last value added Calculated can be saved', (
      tester,
    ) async {
      _user = UserEntityFixtures.middleAgedActiveFemaleWantingToLoseWeight;
      await openDialog(tester);
      await tester.tap(find.text(l10nEn.kcalGoalModeCalculatedLabel));
      await tester.pumpAndSettle();

      expect(hint, findsNothing);
      await tapOk(tester);
      expect(settingsBloc.savedFixedGoals, [null]);
    });
  });

  group('in Wh', () {
    testWidgets('shows a stored fixed goal converted to Wh', (tester) async {
      settingsBloc.storedFixedGoal = 2000;
      await openDialog(tester, energyUnit: EnergyUnit.wh);

      // 2000 kcal × 4.184 / 3.6 = 2324.4 Wh.
      expect(fieldText(tester), '2324');
      expect(find.text(l10nEn.whLabel), findsOneWidget);
      expect(find.text(l10nEn.settingsWhGoalLabel), findsOneWidget);
    });

    for (final wh in [1400, 2001, 2500, 9999]) {
      testWidgets('$wh Wh is stored in kcal and still reads $wh', (
        tester,
      ) async {
        settingsBloc.storedFixedGoal = 2000;
        await openDialog(tester, energyUnit: EnergyUnit.wh);
        await tester.enterText(find.byType(TextField), '$wh');
        await tapOk(tester);

        final saved = settingsBloc.savedFixedGoals.single!;
        expect(saved, closeTo(wh * 3.6 / 4.184, 1e-9));

        settingsBloc.storedFixedGoal = saved;
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(fieldText(tester), '$wh');

        // An untouched field saves exactly what was stored.
        await tapOk(tester);
        expect(settingsBloc.savedFixedGoals.last, saved);
      });
    }

    testWidgets('clamps to the range in kcal', (tester) async {
      settingsBloc.storedFixedGoal = 2000;
      await openDialog(tester, energyUnit: EnergyUnit.wh);

      // More than 500, but only 430 kcal.
      await tester.enterText(find.byType(TextField), '500');
      await tapOk(tester);

      expect(settingsBloc.savedFixedGoals, [Ranges.minFixedDailyKcalGoal]);
    });
  });
}
