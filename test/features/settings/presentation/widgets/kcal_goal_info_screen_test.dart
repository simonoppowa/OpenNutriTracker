import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/domain/entity/kcal_goal_breakdown_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_breakdown_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/kcal_goal_info_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';
import '../../../../helpers/test_l10n.dart';

/// Renders the transparency screen against breakdowns computed by the real
/// [KcalGoalBreakdownEntity.compute] and asserts the *displayed strings*
/// equal independently hand-computed values. This pins the whole chain —
/// math, formatting, and rounding conventions (energy rounds to nearest,
/// matching the dashboard, #1469) — so the screen cannot silently drift from the numbers the
/// rest of the app shows.
class _FakeBreakdownUsecase extends Fake
    implements GetKcalGoalBreakdownUsecase {
  final KcalGoalBreakdownEntity breakdown;

  _FakeBreakdownUsecase(this.breakdown);

  @override
  Future<KcalGoalBreakdownEntity> getBreakdown() async => breakdown;
}

UserEntity _buildUser({
  UserGenderEntity gender = UserGenderEntity.male,
  CaloriesProfileEntity? caloriesProfile,
  UserWeightGoalEntity goal = UserWeightGoalEntity.loseWeight,
  UserPALEntity pal = UserPALEntity.active,
  double? weeklyWeightGoalKg,
  double? targetWeightKg,
  bool taperEnabled = false,
  double weightKG = 80.0,
}) {
  // Yesterday (not `day - 1`) so the date stays valid on the 1st of the
  // month; captured once so components can't straddle a midnight rollover.
  final yesterday = DateTime.now().subtract(const Duration(days: 1));
  return UserEntity(
    birthday: DateTime(yesterday.year - 30, yesterday.month, yesterday.day),
    heightCM: 180.0,
    weightKG: weightKG,
    gender: gender,
    goal: goal,
    pal: pal,
    caloriesProfile: caloriesProfile,
    weeklyWeightGoalKg: weeklyWeightGoalKg,
    targetWeightKg: targetWeightKg,
    caloriesTaperEnabled: taperEnabled,
  );
}

Widget _wrap(KcalGoalBreakdownEntity breakdown, {bool usesKilojoules = false}) {
  return ChangeNotifierProvider(
    create: (_) => EnergyUnitProvider(usesKilojoules: usesKilojoules),
    child: MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.supportedLocales,
      home: KcalGoalInfoScreen(usecase: _FakeBreakdownUsecase(breakdown)),
    ),
  );
}

Future<void> _pump(
  WidgetTester tester,
  KcalGoalBreakdownEntity breakdown, {
  bool usesKilojoules = false,
}) async {
  // Tall viewport so the lazy ListView inflates every card — the tests
  // assert content across the whole screen, including the last cards.
  tester.view.physicalSize = const Size(1200, 4500);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_wrap(breakdown, usesKilojoules: usesKilojoules));
  await tester.pumpAndSettle();
}

void main() {
  group('KcalGoalInfoScreen', () {
    // Reference case, hand-computed from IOM 2005 p. 204. PA multiplies the
    // weight *and* height terms — see #987, which is why these numbers moved.
    // TDEE = 864 − 9.72×30 + 1.27×(14.2×80 + 503×1.80)
    //      = 572.4 + 1.27×2041.4 = 3164.98
    // Goal = 3164.98 − 500 + 150 + 320 = 3134.98
    KcalGoalBreakdownEntity maleBreakdown() => KcalGoalBreakdownEntity.compute(
      user: _buildUser(),
      userKcalAdjustment: 150,
      totalKcalActivities: 320,
    );

    testWidgets('shows the hand-computed input values', (tester) async {
      await _pump(tester, maleBreakdown());

      expect(find.text('30 years'), findsOneWidget);
      expect(find.text('180 cm'), findsOneWidget);
      expect(find.text('80.0 kg'), findsOneWidget);
      expect(find.text('Active'), findsWidgets);
      expect(find.text('Lose Weight'), findsOneWidget);
    });

    testWidgets('explains Mifflin-St Jeor when it is chosen, and does not '
        'name IOM', (tester) async {
      await _pump(
        tester,
        KcalGoalBreakdownEntity.compute(
          user: _buildUser(),
          energyEquation: EnergyEquationEntity.mifflinStJeor,
          totalKcalActivities: 0,
        ),
      );

      expect(
        find.text(l10nEn.kcalGoalInfoTdeeExplanationMifflin),
        findsOneWidget,
      );
      expect(find.textContaining('IOM'), findsNothing);
      expect(find.text(l10nEn.kcalGoalInfoPaRowLabel), findsNothing);
      expect(find.text('1.80'), findsOneWidget);
      // 1780 at rest × 1.8 = 3204; minus 500 = 2704.
      expect(
        find.text(
          '(10 × 80.0 + 6.25 × 180.0 − 5 × 30 + 5) × 1.80\n= 3204 kcal',
        ),
        findsOneWidget,
      );
      expect(find.text('2704 kcal'), findsOneWidget);
    });

    testWidgets('shows both Mifflin-St Jeor sides for the averaged profile', (
      tester,
    ) async {
      await _pump(
        tester,
        KcalGoalBreakdownEntity.compute(
          user: _buildUser(gender: UserGenderEntity.nonBinary),
          energyEquation: EnergyEquationEntity.mifflinStJeor,
          totalKcalActivities: 0,
        ),
      );

      expect(find.textContaining('5 × 30 + 5) × 1.80'), findsOneWidget);
      // 1614 × 1.8 = 2905.2
      expect(
        find.textContaining('5 × 30 − 161) × 1.80\n= 2905 kcal'),
        findsOneWidget,
      );
    });

    testWidgets('explains a weekday target and leaves the calculated steps '
        'out of the sum (#749)', (tester) async {
      await _pump(
        tester,
        KcalGoalBreakdownEntity.compute(
          user: _buildUser(),
          userKcalAdjustment: 150,
          totalKcalActivities: 320,
          scheduledKcalTarget: 2400,
          scheduledWeekday: DateTime.saturday,
        ),
      );

      expect(
        find.textContaining('Today it replaces steps 1 to 3'),
        findsOneWidget,
      );
      expect(find.text('Target for Saturday'), findsNWidgets(2));
      expect(find.text('2400 kcal'), findsNWidgets(2));
      expect(find.text('2720 kcal'), findsOneWidget);
      // Its own step card only, not the result card as well.
      expect(find.text('Your TDEE'), findsOneWidget);
      expect(find.text('Estimated maintenance (TDEE)'), findsNothing);
    });

    testWidgets('explains a target for a single date without naming the '
        'weekday (#749)', (tester) async {
      await _pump(
        tester,
        KcalGoalBreakdownEntity.compute(
          user: _buildUser(),
          totalKcalActivities: 320,
          scheduledKcalTarget: 2400,
        ),
      );

      expect(find.textContaining('target for this date'), findsOneWidget);
      expect(find.textContaining('for this weekday'), findsNothing);
      expect(find.text('Target for today'), findsNWidgets(2));
      expect(find.text('2720 kcal'), findsOneWidget);
    });

    testWidgets('says nothing about weekdays on a day without a target', (
      tester,
    ) async {
      await _pump(tester, maleBreakdown());

      expect(find.textContaining('Target for'), findsNothing);
      expect(find.text('Estimated maintenance (TDEE)'), findsOneWidget);
    });

    testWidgets('shows PAL and PA values from the IOM tables', (tester) async {
      await _pump(tester, maleBreakdown());

      expect(find.text('1.75'), findsOneWidget); // PAL for "active"
      expect(find.text('1.27'), findsOneWidget); // male PA at PAL 1.75
    });

    testWidgets('shows the substituted IOM formula and rounded TDEE', (
      tester,
    ) async {
      await _pump(tester, maleBreakdown());

      expect(
        find.textContaining(
          '864 − 9.72 × 30 + 1.27 × (14.2 × 80.0 + 503 × 1.80)',
        ),
        findsOneWidget,
      );
      // Box result rounds exactly like the summary rows do.
      expect(find.textContaining('= 3165 kcal'), findsOneWidget);
      // TDEE appears twice: TDEE card result row + result card line.
      expect(find.text('3165 kcal'), findsNWidgets(2));
    });

    testWidgets('shows every goal component with an explicit sign', (
      tester,
    ) async {
      await _pump(tester, maleBreakdown());

      // Without a taper the same value fills the base row, the applied
      // row, and the result-card line.
      expect(find.text('−500 kcal'), findsNWidgets(3));
      expect(find.text('+150 kcal'), findsNWidgets(2));
      expect(find.text('+320 kcal'), findsNWidgets(2));
      expect(
        find.text(l10nEn.kcalGoalInfoAdjustmentExplanationFlat),
        findsOneWidget,
      );
    });

    testWidgets('total equals the hand-computed goal, rounded like home', (
      tester,
    ) async {
      await _pump(tester, maleBreakdown());

      // 3134.98 rounds to 3135 — identical to the dashboard (#1469).
      expect(find.text('3135 kcal'), findsOneWidget);
    });

    testWidgets('macro card shows the hand-computed gram targets', (
      tester,
    ) async {
      await _pump(tester, maleBreakdown());

      // The goal shows rounded (3135); grams still truncate, like the
      // dashboard tiles. Carbs: 3134.98 × 0.60 ÷ 4 = 470.25 → 470 g. Fat: ×0.25 ÷ 9 = 87.08 → 87 g.
      // Protein: ×0.15 ÷ 4 = 117.56 → 117 g.
      expect(find.textContaining('3135 × 60 % ÷ 4 = 470 g'), findsOneWidget);
      expect(find.textContaining('3135 × 25 % ÷ 9 = 87 g'), findsOneWidget);
      expect(find.textContaining('3135 × 15 % ÷ 4 = 117 g'), findsOneWidget);
      expect(find.text('470 g'), findsOneWidget);
      expect(find.text('87 g'), findsOneWidget);
      expect(find.text('117 g'), findsOneWidget);
    });

    testWidgets('kJ mode converts summary rows but keeps the formula in kcal', (
      tester,
    ) async {
      await _pump(tester, maleBreakdown(), usesKilojoules: true);

      // 3134.98 kcal × 4.184 = 13116.7 → 13117 kJ (rounded).
      expect(find.text('13117 kJ'), findsOneWidget);
      // 3164.98 kcal × 4.184 = 13242.3 → 13242 kJ.
      expect(find.text('13242 kJ'), findsNWidgets(2));
      // The IOM equation is defined in kcal, so the box must stay kcal.
      expect(find.textContaining('= 3165 kcal'), findsOneWidget);
    });

    testWidgets('taper case shows base and tapered adjustment plus the note', (
      tester,
    ) async {
      // 3 kg above a 75 kg target with the taper on → factor 0.5.
      final breakdown = KcalGoalBreakdownEntity.compute(
        user: _buildUser(
          weightKG: 78.0,
          targetWeightKg: 75.0,
          taperEnabled: true,
        ),
        totalKcalActivities: 0,
      );
      await _pump(tester, breakdown);

      expect(find.text('−500 kcal'), findsOneWidget); // base row only
      expect(find.text('−250 kcal'), findsNWidgets(2)); // applied + result
      expect(find.text(l10nEn.kcalGoalInfoTaperNote), findsOneWidget);
    });

    testWidgets('taper note is absent when no taper is active', (tester) async {
      await _pump(tester, maleBreakdown());

      expect(find.text(l10nEn.kcalGoalInfoTaperNote), findsNothing);
    });

    testWidgets('weekly rate shows its explanation and 1100-based adjustment', (
      tester,
    ) async {
      final breakdown = KcalGoalBreakdownEntity.compute(
        user: _buildUser(weeklyWeightGoalKg: -0.5),
        totalKcalActivities: 0,
      );
      await _pump(tester, breakdown);

      // −0.5 kg/week × 1100 = −550 kcal/day (base, applied, result rows).
      expect(find.text('−550 kcal'), findsNWidgets(3));
      expect(
        find.text(l10nEn.kcalGoalInfoAdjustmentExplanationWeekly),
        findsOneWidget,
      );
      expect(
        find.text(l10nEn.kcalGoalInfoAdjustmentExplanationFlat),
        findsNothing,
      );
    });

    testWidgets('a weekly rate names itself in the summary, not the goal', (
      tester,
    ) async {
      // The rate wins over the goal, so the goal's name can contradict the
      // number beside it.
      final breakdown = KcalGoalBreakdownEntity.compute(
        user: _buildUser(
          goal: UserWeightGoalEntity.maintainWeight,
          weeklyWeightGoalKg: -0.5,
        ),
        totalKcalActivities: 0,
      );
      await _pump(tester, breakdown);

      expect(
        find.text(l10nEn.kcalGoalInfoSummaryGoalRow('Maintain Weight')),
        findsNothing,
      );
      expect(find.text(l10nEn.weeklyWeightGoalLabel), findsNWidgets(2));
    });

    testWidgets('female profile uses the female formula constants only', (
      tester,
    ) async {
      final breakdown = KcalGoalBreakdownEntity.compute(
        user: _buildUser(gender: UserGenderEntity.female),
        totalKcalActivities: 0,
      );
      await _pump(tester, breakdown);

      expect(find.textContaining('387 − 7.31 × 30'), findsOneWidget);
      expect(find.textContaining('864 −'), findsNothing);
      expect(find.text(l10nEn.kcalGoalInfoAveragedNote), findsNothing);
    });

    testWidgets('non-binary averaged profile shows both reference sides', (
      tester,
    ) async {
      final breakdown = KcalGoalBreakdownEntity.compute(
        user: _buildUser(gender: UserGenderEntity.nonBinary),
        totalKcalActivities: 0,
      );
      await _pump(tester, breakdown);

      expect(find.textContaining('864 − 9.72 × 30'), findsOneWidget);
      expect(find.textContaining('387 − 7.31 × 30'), findsOneWidget);
      expect(find.text(l10nEn.kcalGoalInfoAveragedNote), findsOneWidget);
      expect(
        find.textContaining(l10nEn.kcalGoalInfoMaleReferenceLabel),
        findsWidgets,
      );
      expect(
        find.textContaining(l10nEn.kcalGoalInfoFemaleReferenceLabel),
        findsWidgets,
      );
    });

    testWidgets('counts one year in the singular', (tester) async {
      final breakdown = KcalGoalBreakdownEntity.compute(
        user: UserEntity(
          birthday: DateTime.now().subtract(const Duration(days: 500)),
          heightCM: 180,
          weightKG: 80,
          gender: UserGenderEntity.male,
          goal: UserWeightGoalEntity.maintainWeight,
          pal: UserPALEntity.active,
        ),
        totalKcalActivities: 0,
      );
      await _pump(tester, breakdown);

      expect(find.text('1 year'), findsOneWidget);
    });

    testWidgets('custom macro split is rendered with its own percentages', (
      tester,
    ) async {
      final breakdown = KcalGoalBreakdownEntity.compute(
        user: _buildUser(),
        totalKcalActivities: 0,
        userCarbsGoalPct: 0.4,
        userFatsGoalPct: 0.3,
        userProteinsGoalPct: 0.3,
      );
      await _pump(tester, breakdown);

      expect(find.textContaining('× 40 % ÷ 4'), findsOneWidget);
      expect(find.textContaining('× 30 % ÷ 9'), findsOneWidget);
      expect(find.textContaining('× 30 % ÷ 4'), findsOneWidget);
    });

    testWidgets('gram macro goals show as set, without the split formula '
        '(#642)', (tester) async {
      final breakdown = KcalGoalBreakdownEntity.compute(
        user: _buildUser(),
        totalKcalActivities: 320,
        macroGramGoals: (carbs: 20, protein: 120, fat: 140),
      );
      await _pump(tester, breakdown);

      expect(
        find.text(l10nEn.kcalGoalInfoMacroGramsExplanation),
        findsOneWidget,
      );
      expect(find.text(l10nEn.kcalGoalInfoMacroExplanation), findsNothing);
      expect(find.textContaining('% ÷'), findsNothing);
      expect(find.text('20 g'), findsOneWidget);
      expect(find.text('120 g'), findsOneWidget);
      expect(find.text('140 g'), findsOneWidget);
    });

    // Edge-to-edge draws the navigation bar over the list; its end clears
    // the bar so the last row is not under it.
    testWidgets('the list ends above the navigation bar', (tester) async {
      // A 48 dp bar; _pump renders at 1x.
      tester.view.padding = const FakeViewPadding(bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(bottom: 48);
      await _pump(tester, maleBreakdown());

      final padding = tester.widget<ListView>(find.byType(ListView)).padding!;
      expect(
        padding.resolve(TextDirection.ltr).bottom,
        greaterThanOrEqualTo(48),
      );
    });
  });
}
