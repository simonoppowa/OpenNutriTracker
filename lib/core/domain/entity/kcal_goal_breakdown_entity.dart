import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/utils/calc/active_energy_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/calc/pal_calc.dart';
import 'package:opennutritracker/core/utils/calc/tdee_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';

/// Snapshot of every variable and intermediate result that goes into the
/// daily kcal goal, for the transparency screen ("How your calorie goal is
/// calculated").
///
/// All values are computed through the same [CalorieGoalCalc] / [TDEECalc] /
/// [PalCalc] code paths the home screen uses, so [totalKcalGoal] here is
/// always identical to the goal the rest of the app shows — the breakdown
/// can't drift from the real calculation.
class KcalGoalBreakdownEntity extends Equatable {
  // Inputs, copied so the breakdown is a stable snapshot.
  final int age;
  final double heightCM;
  final double weightKG;
  final UserGenderEntity gender;
  final CaloriesProfileEntity? caloriesProfile;
  final UserPALEntity palCategory;
  final UserWeightGoalEntity goal;
  final double? weeklyWeightGoalKg;
  final double? targetWeightKg;
  final bool taperEnabled;

  // Step 1 — TDEE. The male / female sides are null when that reference
  // formula does not participate in the user's TDEE (e.g. [paMaleFormula]
  // is null for a binary female profile). For the non-binary averaged
  // profile both sides are set and [tdeeKcal] is their midpoint.
  //
  // [palValue] is the one [energyEquation] uses. The PA coefficients belong
  // to the IOM equation, so both are null with Mifflin-St Jeor.
  final EnergyEquationEntity energyEquation;
  final double palValue;
  final double? paMaleFormula;
  final double? paFemaleFormula;
  final double? tdeeMaleReferenceKcal;
  final double? tdeeFemaleReferenceKcal;
  final double tdeeKcal;

  // Step 2 — weight-goal adjustment. [baseAdjustmentKcal] is the raw
  // deficit / surplus (flat ±500 or weekly rate × 1100);
  // [effectiveAdjustmentKcal] is what actually enters the goal after the
  // optional target-weight taper.
  final double baseAdjustmentKcal;
  final double effectiveAdjustmentKcal;

  // Step 3 — manual offset from Settings (0 when unset).
  final double manualKcalAdjustment;

  // Step 4 — kcal burned by today's logged activities.
  final double activityKcal;

  /// The user's fixed daily goal (#671), or null when the goal is
  /// calculated. Only a usable value lands here; see
  /// [CalorieGoalCalc.validFixedKcalGoal]. When set, steps 1–3 above are
  /// still filled in for reference but do not enter [totalKcalGoal].
  final double? fixedKcalGoal;

  /// The target set for today's weekday, or null on a day without one. It
  /// replaces steps 1 to 3, and a [fixedKcalGoal] too (#749).
  final double? scheduledKcalTarget;

  /// The ISO weekday [scheduledKcalTarget] is set for.
  final int? scheduledWeekday;

  /// The goal from active energy (#1756), null while it is not in use today.
  /// Its parts replace step 1 and leave [activityKcal] out, unless its
  /// `fallback` says why the goal goes by the activity level after all.
  final ActiveEnergyGoal? activeEnergyGoal;

  /// The resulting goal: [scheduledKcalTarget], or without one
  /// [fixedKcalGoal], or without either
  /// TDEE + effective adjustment + manual offset, plus activity kcal. Always
  /// equals [CalorieGoalCalc.getTotalKcalGoal] for the same inputs, or
  /// [ActiveEnergyGoalCalc.getGoal] when that decides.
  final double totalKcalGoal;

  // Macronutrient split derived from [totalKcalGoal]. The fractions are the
  // effective ones — the user's custom split when set, otherwise the
  // [MacroCalc] defaults (0.60 / 0.25 / 0.15) — and the gram goals come from
  // the same [MacroCalc] calls the home screen uses.
  final double carbsFractionGoal;
  final double fatsFractionGoal;
  final double proteinsFractionGoal;
  final double carbsGoalGrams;
  final double fatsGoalGrams;
  final double proteinsGoalGrams;

  /// #642: the gram goals are the user's own, not derived from
  /// [totalKcalGoal]; the fractions above are then unused.
  final bool macroGoalsInGrams;

  const KcalGoalBreakdownEntity({
    required this.age,
    required this.heightCM,
    required this.weightKG,
    required this.gender,
    required this.caloriesProfile,
    required this.palCategory,
    required this.goal,
    required this.weeklyWeightGoalKg,
    required this.targetWeightKg,
    required this.taperEnabled,
    required this.energyEquation,
    required this.palValue,
    required this.paMaleFormula,
    required this.paFemaleFormula,
    required this.tdeeMaleReferenceKcal,
    required this.tdeeFemaleReferenceKcal,
    required this.tdeeKcal,
    required this.baseAdjustmentKcal,
    required this.effectiveAdjustmentKcal,
    required this.manualKcalAdjustment,
    required this.activityKcal,
    this.fixedKcalGoal,
    this.scheduledKcalTarget,
    this.scheduledWeekday,
    this.activeEnergyGoal,
    required this.totalKcalGoal,
    required this.carbsFractionGoal,
    required this.fatsFractionGoal,
    required this.proteinsFractionGoal,
    required this.carbsGoalGrams,
    required this.fatsGoalGrams,
    required this.proteinsGoalGrams,
    this.macroGoalsInGrams = false,
  });

  /// Whether the taper actually changed the adjustment for this snapshot.
  bool get taperChangedAdjustment =>
      taperEnabled && baseAdjustmentKcal != effectiveAdjustmentKcal;

  /// Whether a fixed daily goal replaces the calculated one.
  bool get usesFixedGoal =>
      fixedKcalGoal != null && scheduledKcalTarget == null;

  /// Whether resting and active energy replace the activity level (#1756).
  bool get usesActiveEnergy => activeEnergyGoal?.activeKcal != null;

  /// Whether the averaged non-binary midpoint is in effect.
  bool get usesAveragedReference =>
      tdeeMaleReferenceKcal != null && tdeeFemaleReferenceKcal != null;

  /// The short "how today's target is built" summary (#1308), in whole
  /// units of [energyUnit].
  ///
  /// The rows add up to [KcalGoalSummary.total] exactly, and the total is
  /// [totalKcalGoal] rounded the way every other screen rounds it. Rounding
  /// each term on its own can miss the total by a unit or more (a tapered
  /// −287.5 next to a TDEE of 3164.98), so each row is instead the step
  /// between the rounded running totals, summed in the order
  /// [CalorieGoalCalc.getTotalKcalGoal] sums them. The first row is still
  /// the rounded TDEE shown in step 1.
  ///
  /// A term that contributes nothing once rounded (maintain, no logged
  /// activity, no manual offset, a fully tapered goal) gets no row. The
  /// total is not clamped, because the goal is not clamped anywhere else.
  ///
  /// [scheduledKcalTarget] replaces the first three terms with a single row,
  /// as it does in the calculation (#749). So does a fixed daily goal (#671)
  /// on a day without a target. The activity row stays.
  ///
  /// With [usesActiveEnergy], resting and active energy replace the first
  /// term and there is no activity row. What the daily minimum adds to them
  /// is a row of its own.
  KcalGoalSummary summary([EnergyUnit energyUnit = EnergyUnit.kcal]) {
    int toUnit(double kcal) => energyUnit.fromKcal(kcal).round();

    final scheduled = scheduledKcalTarget;
    final fixed = fixedKcalGoal;
    final measured = usesActiveEnergy ? activeEnergyGoal : null;
    final terms = <(KcalGoalSummaryTerm, double)>[
      if (scheduled != null)
        (KcalGoalSummaryTerm.weekdayTarget, scheduled)
      else if (fixed != null)
        (KcalGoalSummaryTerm.fixedGoal, fixed)
      else ...[
        if (measured != null) ...[
          (KcalGoalSummaryTerm.restingEnergy, measured.restingKcal!),
          (KcalGoalSummaryTerm.activeEnergy, measured.activeKcal!),
        ] else
          (KcalGoalSummaryTerm.maintenance, tdeeKcal),
        (KcalGoalSummaryTerm.weightGoal, effectiveAdjustmentKcal),
        (KcalGoalSummaryTerm.manualAdjustment, manualKcalAdjustment),
      ],
      if (measured == null)
        (KcalGoalSummaryTerm.activities, activityKcal)
      else if (measured.raisedToMinimum)
        // The last term takes what is left to the total, see below.
        (KcalGoalSummaryTerm.dailyMinimum, 0),
    ];
    final total = toUnit(totalKcalGoal);
    final rows = <KcalGoalSummaryRow>[];
    var runningKcal = 0.0;
    var shownSoFar = 0;
    for (var i = 0; i < terms.length; i++) {
      final (term, kcal) = terms[i];
      runningKcal += kcal;
      // The last step lands on the shown total itself, so the rows can't
      // drift from it even by a float ulp.
      final shownRunning = i == terms.length - 1 ? total : toUnit(runningKcal);
      final value = shownRunning - shownSoFar;
      shownSoFar = shownRunning;
      if (term.isBase ||
          term == KcalGoalSummaryTerm.activeEnergy ||
          value != 0) {
        rows.add(KcalGoalSummaryRow(term: term, value: value));
      }
    }
    return KcalGoalSummary(rows: rows, total: total);
  }

  factory KcalGoalBreakdownEntity.compute({
    required UserEntity user,
    double? userKcalAdjustment,
    double? fixedKcalGoal,
    EnergyEquationEntity energyEquation = EnergyEquationEntity.defaultEquation,
    required double totalKcalActivities,
    double? userCarbsGoalPct,
    double? userFatsGoalPct,
    double? userProteinsGoalPct,
    MacroGrams? macroGramGoals,
    int? scheduledKcalTarget,
    int? scheduledWeekday,
    ActiveEnergyReading? activeEnergy,
  }) {
    // Resolve which reference formula sides participate, mirroring
    // TDEECalc exactly.
    bool usesMaleSide;
    bool usesFemaleSide;
    switch (user.gender) {
      case UserGenderEntity.male:
        usesMaleSide = true;
        usesFemaleSide = false;
        break;
      case UserGenderEntity.female:
        usesMaleSide = false;
        usesFemaleSide = true;
        break;
      case UserGenderEntity.nonBinary:
        switch (user.caloriesProfile ?? CaloriesProfileEntity.averaged) {
          case CaloriesProfileEntity.averaged:
            usesMaleSide = true;
            usesFemaleSide = true;
            break;
          case CaloriesProfileEntity.estrogenTypical:
            usesMaleSide = false;
            usesFemaleSide = true;
            break;
          case CaloriesProfileEntity.testosteroneTypical:
            usesMaleSide = true;
            usesFemaleSide = false;
            break;
        }
    }

    final double palValue;
    double? paMale;
    double? paFemale;
    double? tdeeMale;
    double? tdeeFemale;
    switch (energyEquation) {
      case EnergyEquationEntity.iom2005:
        palValue = PalCalc.getPALValueFromActivityCategory(user);
        if (usesMaleSide) {
          paMale = PalCalc.getPAValueForFormula(
            palValue: palValue,
            isMaleFormula: true,
          );
          tdeeMale = TDEECalc.iom2005MaleReferenceKcal(user, palValue);
        }
        if (usesFemaleSide) {
          paFemale = PalCalc.getPAValueForFormula(
            palValue: palValue,
            isMaleFormula: false,
          );
          tdeeFemale = TDEECalc.iom2005FemaleReferenceKcal(user, palValue);
        }
      case EnergyEquationEntity.mifflinStJeor:
        palValue = PalCalc.getRestingEnergyMultiplier(user.pal);
        if (usesMaleSide) tdeeMale = TDEECalc.mifflinMaleReferenceKcal(user);
        if (usesFemaleSide) {
          tdeeFemale = TDEECalc.mifflinFemaleReferenceKcal(user);
        }
    }
    final tdee = TDEECalc.getTDEEKcal(user, equation: energyEquation);

    final baseAdjustment = CalorieGoalCalc.getKcalGoalAdjustment(
      user.goal,
      weeklyWeightGoalKg: user.weeklyWeightGoalKg,
    );
    final effectiveAdjustment = CalorieGoalCalc.applyTargetWeightTaper(
      baseAdjustment: baseAdjustment,
      currentWeightKg: user.weightKG,
      targetWeightKg: user.targetWeightKg,
      taperEnabled: user.caloriesTaperEnabled,
    );

    final activeEnergyGoal = activeEnergy == null
        ? null
        : ActiveEnergyGoalCalc.getGoal(
            user,
            reading: activeEnergy,
            loggedActivitiesKcal: totalKcalActivities,
            kcalUserAdjustment: userKcalAdjustment,
            energyEquation: energyEquation,
          );
    final totalGoal =
        activeEnergyGoal?.totalKcal ??
        CalorieGoalCalc.getTotalKcalGoal(
          user,
          totalKcalActivities,
          kcalUserAdjustment: userKcalAdjustment,
          caloriesTaperEnabled: user.caloriesTaperEnabled,
          fixedKcalGoal: fixedKcalGoal,
          energyEquation: energyEquation,
          scheduledKcalTarget: scheduledKcalTarget,
        );

    final carbsGrams = MacroCalc.getTotalCarbsGoal(
      totalGoal,
      userCarbsGoal: userCarbsGoalPct,
    );
    final fatsGrams = MacroCalc.getTotalFatsGoal(
      totalGoal,
      userFatsGoal: userFatsGoalPct,
    );
    final proteinsGrams = MacroCalc.getTotalProteinsGoal(
      totalGoal,
      userProteinsGoal: userProteinsGoalPct,
    );

    return KcalGoalBreakdownEntity(
      age: user.age,
      heightCM: user.heightCM,
      weightKG: user.weightKG,
      gender: user.gender,
      caloriesProfile: user.caloriesProfile,
      palCategory: user.pal,
      goal: user.goal,
      weeklyWeightGoalKg: user.weeklyWeightGoalKg,
      targetWeightKg: user.targetWeightKg,
      taperEnabled: user.caloriesTaperEnabled,
      energyEquation: energyEquation,
      palValue: palValue,
      paMaleFormula: paMale,
      paFemaleFormula: paFemale,
      tdeeMaleReferenceKcal: tdeeMale,
      tdeeFemaleReferenceKcal: tdeeFemale,
      tdeeKcal: tdee,
      baseAdjustmentKcal: baseAdjustment,
      effectiveAdjustmentKcal: effectiveAdjustment,
      manualKcalAdjustment: userKcalAdjustment ?? 0,
      activityKcal: totalKcalActivities,
      fixedKcalGoal: CalorieGoalCalc.validFixedKcalGoal(fixedKcalGoal),
      scheduledKcalTarget: scheduledKcalTarget == null
          ? null
          : CalorieGoalCalc.effectiveScheduledKcalTarget(
              scheduledKcalTarget,
              gender: user.gender,
              caloriesProfile: user.caloriesProfile,
            ),
      scheduledWeekday: scheduledKcalTarget == null ? null : scheduledWeekday,
      activeEnergyGoal: activeEnergyGoal,
      totalKcalGoal: totalGoal,
      carbsFractionGoal: userCarbsGoalPct ?? MacroCalc.defaultCarbsPercentageGoal,
      fatsFractionGoal: userFatsGoalPct ?? MacroCalc.defaultFatsPercentageGoal,
      proteinsFractionGoal:
          userProteinsGoalPct ?? MacroCalc.defaultProteinsPercentageGoal,
      carbsGoalGrams: macroGramGoals?.carbs ?? carbsGrams,
      fatsGoalGrams: macroGramGoals?.fat ?? fatsGrams,
      proteinsGoalGrams: macroGramGoals?.protein ?? proteinsGrams,
      macroGoalsInGrams: macroGramGoals != null,
    );
  }

  @override
  List<Object?> get props => [
    age,
    heightCM,
    weightKG,
    gender,
    caloriesProfile,
    palCategory,
    goal,
    weeklyWeightGoalKg,
    targetWeightKg,
    taperEnabled,
    energyEquation,
    palValue,
    paMaleFormula,
    paFemaleFormula,
    tdeeMaleReferenceKcal,
    tdeeFemaleReferenceKcal,
    tdeeKcal,
    baseAdjustmentKcal,
    effectiveAdjustmentKcal,
    manualKcalAdjustment,
    activityKcal,
    fixedKcalGoal,
    scheduledKcalTarget,
    scheduledWeekday,
    activeEnergyGoal,
    totalKcalGoal,
    carbsFractionGoal,
    fatsFractionGoal,
    proteinsFractionGoal,
    carbsGoalGrams,
    fatsGoalGrams,
    proteinsGoalGrams,
    macroGoalsInGrams,
  ];
}

/// One term of the daily calorie target, in calculation order.
enum KcalGoalSummaryTerm {
  /// The target set for today's weekday, in place of the next three.
  weekdayTarget,

  /// Estimated maintenance energy (TDEE).
  maintenance,

  /// Energy of a whole day at rest. With [activeEnergy] it replaces
  /// [maintenance] when the goal goes by active energy (#1756).
  restingEnergy,

  /// Active energy from Apple Health, so far today.
  activeEnergy,

  /// Deficit or surplus for the weight goal, after the taper.
  weightGoal,

  /// The user's own offset from Settings.
  manualAdjustment,

  /// A fixed daily goal set in Settings (#671). It replaces the three terms
  /// above, so a summary has either it or them.
  fixedGoal,

  /// Energy burned by activities logged today.
  activities,

  /// What lifts a goal from active energy to the recommended daily minimum.
  dailyMinimum;

  /// Whether the other terms are added to this one. Always has a row, and
  /// is a figure of its own rather than a change.
  bool get isBase =>
      this == weekdayTarget ||
      this == fixedGoal ||
      this == maintenance ||
      this == restingEnergy;
}

/// A row of [KcalGoalSummary]: a term and what it adds, in whole display
/// units (negative for a deficit).
class KcalGoalSummaryRow extends Equatable {
  final KcalGoalSummaryTerm term;
  final int value;

  const KcalGoalSummaryRow({required this.term, required this.value});

  @override
  List<Object?> get props => [term, value];
}

/// The rows that build today's target and the target itself, in whole
/// display units. The rows always add up to [total].
class KcalGoalSummary extends Equatable {
  final List<KcalGoalSummaryRow> rows;
  final int total;

  const KcalGoalSummary({required this.rows, required this.total});

  @override
  List<Object?> get props => [rows, total];
}
