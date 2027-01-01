import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/macro_split_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/fake_reload_blocs.dart';
import '../../../../helpers/test_l10n.dart';

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  _FakeSettingsBloc({
    this.inGrams = false,
    this.grams,
    this.kcalGoal = 2000,
    this.split = (carbs: 0.6, protein: 0.15, fat: 0.25),
  });

  final double kcalGoal;
  final MacroGrams split;

  final bool inGrams;
  final MacroGrams? grams;

  MacroGrams? savedGrams;
  List<double>? savedPct;
  int trackedDayUpdates = 0;

  @override
  Future<double?> getUserCarbGoalPct() async => split.carbs;

  @override
  Future<double?> getUserProteinGoalPct() async => split.protein;

  @override
  Future<double?> getUserFatGoalPct() async => split.fat;

  @override
  Future<({bool inGrams, MacroGrams? grams})> getMacroGramGoals() async =>
      (inGrams: inGrams, grams: grams);

  @override
  Future<double> getKcalGoalWithoutActivities() async => kcalGoal;

  @override
  Future<void> setMacroGoals(
    double carbGoalPct,
    double proteinGoalPct,
    double fatGoalPct,
  ) async {
    savedPct = [carbGoalPct, proteinGoalPct, fatGoalPct];
  }

  @override
  Future<void> setMacroGramGoals(
    double carbGrams,
    double proteinGrams,
    double fatGrams,
  ) async {
    savedGrams = (carbs: carbGrams, protein: proteinGrams, fat: fatGrams);
  }

  @override
  Future<DateTime> getCurrentLogicalDay() async => DateTime(2026, 11, 8);

  @override
  Future<void> updateTrackedDay(DateTime day) async => trackedDayUpdates++;

  @override
  void add(SettingsEvent event) {}
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

/// Absolute macro goals in the macro dialog (#642).
void main() {
  setUp(() => ReloadRecorder().register());
  tearDown(() async => locator.reset());

  Future<void> open(
    WidgetTester tester,
    _FakeSettingsBloc bloc, {
    EnergyUnit energyUnit = EnergyUnit.kcal,
  }) async {
    final energy = EnergyUnitProvider(energyUnit: energyUnit);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>.value(
        value: energy,
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => MacroSplitDialog(
                    settingsBloc: bloc,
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

  Finder gramField(String id) => find.descendant(
    of: find.bySemanticsIdentifier(id),
    matching: find.byType(TextField),
  );

  String text(WidgetTester tester, String id) =>
      tester.widget<TextField>(gramField(id)).controller!.text;

  Future<void> switchToGrams(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.macroGoalModeGramsLabel));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
  }

  testWidgets('switching to grams starts at the split of today\'s goal and '
      'hides the sliders', (tester) async {
    await open(tester, _FakeSettingsBloc());
    expect(find.byType(Slider), findsNWidgets(3));

    await switchToGrams(tester);

    expect(find.byType(Slider), findsNothing);
    expect(text(tester, 'macro-split-carbs-grams'), '300');
    expect(text(tester, 'macro-split-protein-grams'), '75');
    // 55.56 g, which Home shows as 55.
    expect(text(tester, 'macro-split-fat-grams'), '55');
    expect(find.text(l10nEn.buttonResetLabel), findsNothing);
  });

  // Home cuts its macro goals to whole grams, so the fields do too.
  for (final kcalGoal in [2000.0, 1999.7, 2031.548]) {
    for (final split in <MacroGrams>[
      (carbs: 0.6, protein: 0.15, fat: 0.25),
      // 0.29 * 100 / 100 is just below 0.29, which can cost a gram.
      (carbs: 0.29, protein: 0.42, fat: 0.29),
      (carbs: 0.35, protein: 0.58, fat: 0.07),
    ]) {
      testWidgets('switching to grams at $kcalGoal kcal and $split starts at '
          'the grams Home shows', (tester) async {
        await open(tester, _FakeSettingsBloc(kcalGoal: kcalGoal, split: split));
        await switchToGrams(tester);

        final onHome = {
          'macro-split-carbs-grams': MacroCalc.getTotalCarbsGoal(
            kcalGoal,
            userCarbsGoal: split.carbs,
          ),
          'macro-split-protein-grams': MacroCalc.getTotalProteinsGoal(
            kcalGoal,
            userProteinsGoal: split.protein,
          ),
          'macro-split-fat-grams': MacroCalc.getTotalFatsGoal(
            kcalGoal,
            userFatsGoal: split.fat,
          ),
        };
        for (final MapEntry(key: id, value: grams) in onHome.entries) {
          expect(text(tester, id), '${grams.toInt()}', reason: id);
        }
      });
    }
  }

  testWidgets('grams start at the split as it would be saved after an '
      'edit', (tester) async {
    await open(tester, _FakeSettingsBloc());

    // The others rebalance to 18.75 and 31.25 %, saved as 19 and 31.
    // Carbs is the first percentage field.
    await tester.enterText(find.byType(TextField).first, '50');
    await switchToGrams(tester);

    expect(text(tester, 'macro-split-carbs-grams'), '250');
    expect(text(tester, 'macro-split-protein-grams'), '95');
    expect(text(tester, 'macro-split-fat-grams'), '68');
  });

  testWidgets('saves typed gram goals as they are, without rebalancing', (
    tester,
  ) async {
    final bloc = _FakeSettingsBloc();
    await open(tester, bloc);
    await switchToGrams(tester);

    await tester.enterText(gramField('macro-split-carbs-grams'), '20');
    await tester.enterText(gramField('macro-split-protein-grams'), '120');
    await tester.enterText(gramField('macro-split-fat-grams'), '140');
    await save(tester);

    expect(bloc.savedGrams, (carbs: 20.0, protein: 120.0, fat: 140.0));
    expect(bloc.savedPct, isNull);
    expect(bloc.trackedDayUpdates, 1);
    expect(find.byType(MacroSplitDialog), findsNothing);
  });

  testWidgets('says what the grams add up to next to the calorie goal', (
    tester,
  ) async {
    await open(tester, _FakeSettingsBloc());
    await switchToGrams(tester);

    await tester.enterText(gramField('macro-split-carbs-grams'), '20');
    await tester.enterText(gramField('macro-split-protein-grams'), '120');
    await tester.enterText(gramField('macro-split-fat-grams'), '140');
    await tester.pump();

    // 20 × 4 + 120 × 4 + 140 × 9 = 1820, which doesn't match 2000: shown,
    // not blocked.
    expect(
      find.text(l10nEn.macroGoalGramsEnergySum('1820', '2000', 'kcal')),
      findsOneWidget,
    );
  });

  testWidgets('the energy line uses kJ when the app does', (tester) async {
    await open(
      tester,
      _FakeSettingsBloc(
        inGrams: true,
        grams: (carbs: 20, protein: 120, fat: 140),
      ),
      energyUnit: EnergyUnit.kJ,
    );

    // 1820 kcal = 7615 kJ, 2000 kcal = 8368 kJ.
    expect(
      find.text(l10nEn.macroGoalGramsEnergySum('7615', '8368', 'kJ')),
      findsOneWidget,
    );
  });

  testWidgets('the energy line uses Wh when the app does', (tester) async {
    await open(
      tester,
      _FakeSettingsBloc(
        inGrams: true,
        grams: (carbs: 20, protein: 120, fat: 140),
      ),
      energyUnit: EnergyUnit.wh,
    );

    // 1820 kcal = 2115 Wh, 2000 kcal = 2324 Wh.
    expect(
      find.text(l10nEn.macroGoalGramsEnergySum('2115', '2324', 'Wh')),
      findsOneWidget,
    );
  });

  testWidgets('an emptied field snaps back to its last value on save', (
    tester,
  ) async {
    final bloc = _FakeSettingsBloc(
      inGrams: true,
      grams: (carbs: 20, protein: 120, fat: 140),
    );
    await open(tester, bloc);
    expect(text(tester, 'macro-split-carbs-grams'), '20');

    await tester.enterText(gramField('macro-split-carbs-grams'), '');
    await save(tester);

    expect(bloc.savedGrams, (carbs: 20.0, protein: 120.0, fat: 140.0));
  });

  testWidgets('a value over the maximum is clamped to it', (tester) async {
    final bloc = _FakeSettingsBloc(
      inGrams: true,
      grams: (carbs: 20, protein: 120, fat: 140),
    );
    await open(tester, bloc);

    await tester.enterText(gramField('macro-split-protein-grams'), '5000');
    await save(tester);

    expect(bloc.savedGrams?.protein, MacroGramGoals.maxGrams);
  });

  // Digits only, 12.5 g was saved as 125 g and 120.0 g as 1000 g.
  for (final (typed, saved) in [
    ('12.5', 13.0),
    ('12,5', 13.0),
    ('12.4', 12.0),
    ('120.0', 120.0),
    ('120,0', 120.0),
    ('120 g', 120.0),
    ('12.', 12.0),
    ('0.4', 0.0),
    ('1000.4', 1000.0),
    ('1000.5', MacroGramGoals.maxGrams),
    // Grouped thousands, as in the calorie goal field: three decimals of a
    // gram are no goal, and 1 g instead of 1000 g is far off.
    ('1,000', 1000.0),
    ('1.000', 1000.0),
    ('1,000 g', 1000.0),
    ('1,200', MacroGramGoals.maxGrams),
    ('0.400', 0.0),
    ('12.345', 12.0),
  ]) {
    testWidgets('$typed pasted as a goal saves ${saved.toInt()} g', (
      tester,
    ) async {
      final bloc = _FakeSettingsBloc(
        inGrams: true,
        grams: (carbs: 20, protein: 120, fat: 140),
      );
      await open(tester, bloc);

      await tester.enterText(gramField('macro-split-carbs-grams'), typed);
      await save(tester);

      expect(bloc.savedGrams, (carbs: saved, protein: 120.0, fat: 140.0));
    });

    testWidgets('$typed typed key by key saves ${saved.toInt()} g', (
      tester,
    ) async {
      final bloc = _FakeSettingsBloc(
        inGrams: true,
        grams: (carbs: 20, protein: 120, fat: 140),
      );
      await open(tester, bloc);

      await tester.enterText(gramField('macro-split-carbs-grams'), '');
      for (final key in typed.split('')) {
        await tester.enterText(
          gramField('macro-split-carbs-grams'),
          text(tester, 'macro-split-carbs-grams') + key,
        );
      }
      await save(tester);

      expect(bloc.savedGrams, (carbs: saved, protein: 120.0, fat: 140.0));
    });
  }

  testWidgets('a decimal goal shows the whole grams it is saved as once the '
      'field is left', (tester) async {
    await open(
      tester,
      _FakeSettingsBloc(
        inGrams: true,
        grams: (carbs: 20, protein: 120, fat: 140),
      ),
    );

    await tester.enterText(gramField('macro-split-carbs-grams'), '12.5');
    await tester.pump();
    // The energy line already counts them: 13 × 4 + 120 × 4 + 140 × 9.
    expect(
      find.text(l10nEn.macroGoalGramsEnergySum('1792', '2000', 'kcal')),
      findsOneWidget,
    );

    await tester.tap(gramField('macro-split-protein-grams'));
    await tester.pumpAndSettle();
    expect(text(tester, 'macro-split-carbs-grams'), '13');
  });

  for (final pasted in ['1.2.3', '1,000.5', '.', '-']) {
    testWidgets('"$pasted" is no number and keeps the goal', (tester) async {
      final bloc = _FakeSettingsBloc(
        inGrams: true,
        grams: (carbs: 20, protein: 120, fat: 140),
      );
      await open(tester, bloc);

      await tester.enterText(gramField('macro-split-carbs-grams'), pasted);
      await save(tester);

      expect(bloc.savedGrams?.carbs, 20);
    });

    // Each key is applied as it is typed, so "1.2.3" passes through 1 g.
    testWidgets('"$pasted" typed key by key keeps the goal', (tester) async {
      final bloc = _FakeSettingsBloc(
        inGrams: true,
        grams: (carbs: 20, protein: 120, fat: 140),
      );
      await open(tester, bloc);

      await tester.enterText(gramField('macro-split-carbs-grams'), '');
      for (final key in pasted.split('')) {
        await tester.enterText(
          gramField('macro-split-carbs-grams'),
          text(tester, 'macro-split-carbs-grams') + key,
        );
      }
      await save(tester);

      expect(bloc.savedGrams?.carbs, 20);
    });
  }

  testWidgets('deleting a goal digit by digit and leaving the field brings '
      'back the whole goal', (tester) async {
    final bloc = _FakeSettingsBloc(
      inGrams: true,
      grams: (carbs: 20, protein: 120, fat: 140),
    );
    await open(tester, bloc);

    for (final left in ['12', '1', '']) {
      await tester.enterText(gramField('macro-split-protein-grams'), left);
    }
    await tester.pump();
    // The energy line shows what a save would store.
    expect(
      find.text(l10nEn.macroGoalGramsEnergySum('1820', '2000', 'kcal')),
      findsOneWidget,
    );
    await tester.tap(gramField('macro-split-fat-grams'));
    await tester.pumpAndSettle();
    expect(text(tester, 'macro-split-protein-grams'), '120');

    await save(tester);
    expect(bloc.savedGrams, (carbs: 20.0, protein: 120.0, fat: 140.0));
  });

  testWidgets('an emptied field goes back to the goal set before it, not the '
      'one the dialog opened with', (tester) async {
    final bloc = _FakeSettingsBloc(
      inGrams: true,
      grams: (carbs: 20, protein: 120, fat: 140),
    );
    await open(tester, bloc);

    await tester.enterText(gramField('macro-split-protein-grams'), '150');
    await tester.tap(gramField('macro-split-fat-grams'));
    await tester.pumpAndSettle();
    await tester.enterText(gramField('macro-split-protein-grams'), '15');
    await tester.enterText(gramField('macro-split-protein-grams'), '');
    await save(tester);

    expect(bloc.savedGrams?.protein, 150);
  });

  testWidgets('the energy line counts a goal over the maximum as the '
      'maximum', (tester) async {
    await open(
      tester,
      _FakeSettingsBloc(
        inGrams: true,
        grams: (carbs: 20, protein: 120, fat: 140),
      ),
    );

    await tester.enterText(gramField('macro-split-protein-grams'), '5000');
    await tester.pump();

    // 20 × 4 + 1000 × 4 + 140 × 9.
    expect(
      find.text(l10nEn.macroGoalGramsEnergySum('5340', '2000', 'kcal')),
      findsOneWidget,
    );
  });

  // Stripping the characters between two numbers joined them: "20-30 g" was
  // saved as the 1000 g maximum.
  for (final pasted in [
    '20-30',
    '20-30 g',
    '20 \u2013 30 g',
    '120 g (480 kcal)',
    '20/30',
    '1 200',
    '-20 g',
    '1.2e3',
    '480 kcal',
    'g',
  ]) {
    testWidgets('"$pasted" pasted as a goal is refused', (tester) async {
      final bloc = _FakeSettingsBloc(
        inGrams: true,
        grams: (carbs: 20, protein: 120, fat: 140),
      );
      await open(tester, bloc);

      await tester.enterText(gramField('macro-split-carbs-grams'), pasted);
      expect(text(tester, 'macro-split-carbs-grams'), '20');

      await save(tester);
      expect(bloc.savedGrams, (carbs: 20.0, protein: 120.0, fat: 140.0));
    });
  }

  testWidgets('all three at 0 g disables OK and says why', (tester) async {
    final bloc = _FakeSettingsBloc(
      inGrams: true,
      grams: (carbs: 20, protein: 120, fat: 140),
    );
    await open(tester, bloc);

    for (final id in [
      'macro-split-carbs-grams',
      'macro-split-protein-grams',
      'macro-split-fat-grams',
    ]) {
      await tester.enterText(gramField(id), '0');
    }
    await tester.pump();

    expect(find.text(l10nEn.macroGoalGramsAllZero), findsOneWidget);
    final ok = tester.widget<TextButton>(
      find.ancestor(
        of: find.text(l10nEn.dialogOKLabel),
        matching: find.byType(TextButton),
      ),
    );
    expect(ok.onPressed, isNull);
    expect(bloc.savedGrams, isNull);
  });

  testWidgets('0 g carbs on its own is a valid keto goal', (tester) async {
    final bloc = _FakeSettingsBloc(
      inGrams: true,
      grams: (carbs: 20, protein: 120, fat: 140),
    );
    await open(tester, bloc);

    await tester.enterText(gramField('macro-split-carbs-grams'), '0');
    await save(tester);

    expect(bloc.savedGrams, (carbs: 0.0, protein: 120.0, fat: 140.0));
  });

  testWidgets('switching back to percent and saving stores the split, which '
      'turns gram goals off', (tester) async {
    final bloc = _FakeSettingsBloc(
      inGrams: true,
      grams: (carbs: 20, protein: 120, fat: 140),
    );
    await open(tester, bloc);
    expect(find.byType(Slider), findsNothing);

    await tester.tap(find.text(l10nEn.macroGoalModePercentLabel));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNWidgets(3));
    await save(tester);

    expect(bloc.savedPct, [60, 15, 25]);
    expect(bloc.savedGrams, isNull);
  });

  testWidgets('stored grams are kept across a switch to percent and back', (
    tester,
  ) async {
    await open(
      tester,
      _FakeSettingsBloc(grams: (carbs: 20, protein: 120, fat: 140)),
    );

    await switchToGrams(tester);

    expect(text(tester, 'macro-split-carbs-grams'), '20');
    expect(text(tester, 'macro-split-fat-grams'), '140');
  });

  testWidgets('each gram field is named for screen readers', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester, _FakeSettingsBloc());
    await switchToGrams(tester);

    for (final (id, label) in [
      ('macro-split-carbs-grams', l10nEn.carbsLabel),
      ('macro-split-protein-grams', l10nEn.proteinLabel),
      ('macro-split-fat-grams', l10nEn.fatLabel),
    ]) {
      final data = tester.getSemantics(gramField(id)).getSemanticsData();
      expect(data.label, contains(label), reason: id);
      expect(data.flagsCollection.isTextField, isTrue, reason: id);
    }
    semantics.dispose();
  });

  testWidgets('cancel saves nothing', (tester) async {
    final bloc = _FakeSettingsBloc();
    await open(tester, bloc);
    await switchToGrams(tester);
    await tester.enterText(gramField('macro-split-carbs-grams'), '20');

    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();

    expect(bloc.savedGrams, isNull);
    expect(bloc.savedPct, isNull);
  });
}
