import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';
import 'package:opennutritracker/core/domain/entity/kcal_goal_breakdown_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/kcal_goal_info_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/test_l10n.dart';

/// "How your calorie goal is calculated" while the goal goes by active energy
/// (#1756): its parts in place of the activity level, or why not.
void main() {
  final yesterday = DateTime.now().subtract(const Duration(days: 1));

  KcalGoalBreakdownEntity breakdown(
    ActiveEnergyReading? reading, {
    double activities = 0,
    UserGenderEntity gender = UserGenderEntity.male,
  }) => KcalGoalBreakdownEntity.compute(
    user: UserEntity(
      birthday: DateTime(yesterday.year - 30, yesterday.month, yesterday.day),
      heightCM: 180,
      weightKG: 80,
      gender: gender,
      goal: UserWeightGoalEntity.loseWeight,
      pal: UserPALEntity.lowActive,
    ),
    totalKcalActivities: activities,
    activeEnergy: reading,
  );

  Future<void> pump(
    WidgetTester tester,
    KcalGoalBreakdownEntity breakdown, {
    Size size = const Size(1200, 4500),
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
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
          // The page keeps the breakdown it was opened with.
          home: KcalGoalInfoScreen(key: UniqueKey(), breakdown: breakdown),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String? summaryRow(WidgetTester tester, String term) => tester
      .widgetList<Text>(find.byKey(ValueKey('kcal-goal-summary-$term')))
      .firstOrNull
      ?.data;

  testWidgets('shows resting and active energy in place of the activity '
      'level, and no logged activities', (tester) async {
    await pump(
      tester,
      breakdown(const ActiveEnergyReading.measured(650), activities: 300),
    );

    expect(summaryRow(tester, 'restingEnergy'), '1780 kcal');
    expect(summaryRow(tester, 'activeEnergy'), '+650 kcal');
    expect(summaryRow(tester, 'weightGoal'), '−500 kcal');
    expect(summaryRow(tester, 'total'), '1930 kcal');
    expect(summaryRow(tester, 'maintenance'), isNull);
    expect(summaryRow(tester, 'activities'), isNull);

    expect(find.text(l10nEn.kcalGoalInfoActiveEnergySection), findsOneWidget);
    expect(
      find.text(l10nEn.kcalGoalInfoActiveEnergyExplanation),
      findsOneWidget,
    );
    expect(
      find.textContaining('10 × 80.0 + 6.25 × 180.0 − 5 × 30 + 5'),
      findsOneWidget,
    );
    expect(
      find.text(l10nEn.kcalGoalInfoActiveEnergyActivitiesNote),
      findsOneWidget,
    );
    // Nothing that says the opposite.
    expect(find.text(l10nEn.kcalGoalInfoTdeeSection), findsNothing);
    expect(find.text(l10nEn.kcalGoalInfoActivitySection), findsNothing);
    expect(find.text(l10nEn.kcalGoalInfoActivityExplanation), findsNothing);
    expect(find.text(l10nEn.activityLabel), findsNothing);
    // The equation that is used, not the one of the activity level.
    expect(find.text(l10nEn.calculationsTDEEMifflinLabel), findsOneWidget);
    expect(find.text(l10nEn.kcalGoalInfoSummaryEquationLink), findsNothing);
  });

  testWidgets('the averaged reference shows its own constant', (tester) async {
    await pump(
      tester,
      breakdown(
        const ActiveEnergyReading.measured(650),
        gender: UserGenderEntity.nonBinary,
      ),
    );
    expect(
      find.textContaining('10 × 80.0 + 6.25 × 180.0 − 5 × 30 − 78'),
      findsOneWidget,
    );
  });

  testWidgets('says when the daily minimum holds the goal up', (tester) async {
    await pump(tester, breakdown(const ActiveEnergyReading.measured(40)));
    expect(summaryRow(tester, 'dailyMinimum'), '+180 kcal');
    expect(summaryRow(tester, 'total'), '1500 kcal');
    expect(
      find.text(l10nEn.kcalGoalInfoActiveEnergyMinimumNote),
      findsOneWidget,
    );

    await pump(tester, breakdown(const ActiveEnergyReading.measured(650)));
    expect(find.text(l10nEn.kcalGoalInfoActiveEnergyMinimumNote), findsNothing);
  });

  for (final (fallback, reason) in [
    (
      ActiveEnergyFallback.noData,
      l10nEn.kcalGoalInfoActiveEnergyFallbackNoData,
    ),
    (
      ActiveEnergyFallback.readFailed,
      l10nEn.kcalGoalInfoActiveEnergyFallbackReadFailed,
    ),
    (
      ActiveEnergyFallback.implausible,
      l10nEn.kcalGoalInfoActiveEnergyFallbackImplausible,
    ),
  ]) {
    testWidgets('without a usable value (${fallback.name}) it says why, above '
        'the steps by activity level', (tester) async {
      await pump(
        tester,
        breakdown(ActiveEnergyReading.missing(fallback), activities: 300),
      );

      expect(find.text(reason), findsOneWidget);
      expect(
        find.text(l10nEn.kcalGoalInfoActiveEnergyFallbackNote),
        findsOneWidget,
      );
      expect(summaryRow(tester, 'activities'), '+300 kcal');
      expect(summaryRow(tester, 'restingEnergy'), isNull);
      expect(find.text(l10nEn.kcalGoalInfoTdeeSection), findsOneWidget);
      expect(find.text(l10nEn.kcalGoalInfoActivitySection), findsOneWidget);
    });
  }

  testWidgets('with the switch off nothing mentions it', (tester) async {
    await pump(tester, breakdown(null));
    expect(
      find.text(l10nEn.kcalGoalInfoActiveEnergyFallbackSection),
      findsNothing,
    );
    expect(find.text(l10nEn.kcalGoalInfoActiveEnergySection), findsNothing);
    expect(find.text(l10nEn.kcalGoalInfoTdeeSection), findsOneWidget);
  });

  testWidgets('fits a narrow phone at twice the text size', (tester) async {
    await pump(
      tester,
      breakdown(const ActiveEnergyReading.measured(40)),
      size: const Size(320, 9000),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });
}
