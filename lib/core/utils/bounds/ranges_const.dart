import 'package:opennutritracker/core/utils/calc/unit_calc.dart';

class Ranges {
  static const Duration maxAge = Duration(days: 365 * 130);

  /// Youngest accepted age. 13 is the digital-consent floor most consumer
  /// apps use, and it keeps the calorie goal away from the ages where the
  /// adult energy equations are furthest from the published child ones.
  static const int minAgeYears = 13;

  /// Below this age the goal is still calculated, but the onboarding form
  /// says out loud that it comes from adult reference equations: the
  /// IOM 2005 formulas behind [TDEECalc] are the adult set, and the IOM
  /// publishes separate equations for children and adolescents.
  ///
  /// This is the applicability floor the source states — p. 204 heads its
  /// equations "ages 19 years and older" — not legal adulthood, which is why
  /// it is 19 and not 18. An 18-year-old gets adult equations too, so they
  /// get the notice as well (#987).
  static const int adultEquationAgeYears = 19;

  static const double maxHeight = 300;
  static const double minHeight = 30;
  static const double maxWeight = 640;
  static const double minWeight = 2;

  // The hard bounds above are wide enough to cover every real person, which
  // also lets a typo like "3" cm or "6" kg through as valid. Values inside
  // the hard bounds but outside the plausible ones are accepted once the
  // user confirms them. A soft check on the way past, not a second wall.
  static const double plausibleMinHeight = 120;
  static const double plausibleMaxHeight = 230;
  static const double plausibleMinWeight = 30;
  static const double plausibleMaxWeight = 300;

  /// Bounds for a typed waist circumference (#1629). They catch typing errors
  /// and say nothing about health: a forgotten decimal mark ("825" for 82.5)
  /// lands above them, a misplaced one ("8.25") or most waists typed in
  /// inches while the app shows cm below.
  static const double minWaistCm = 40;
  static const double maxWaistCm = 300;

  static bool isValidWaistCm(double cm) => cm >= minWaistCm && cm <= maxWaistCm;

  /// The same for a typed hip circumference (#1629). The lower bound is higher
  /// than for the waist, because hips are wider: at 40, a usual "42" typed in
  /// inches while the app shows cm would go through.
  static const double minHipCm = 50;
  static const double maxHipCm = 300;

  static bool isValidHipCm(double cm) => cm >= minHipCm && cm <= maxHipCm;

  /// Bounds for a typed body fat percentage (#1287). They catch typing
  /// errors and say nothing about health: a forgotten decimal mark ("225"
  /// for 22.5) lands above them, a misplaced one ("2.25") below. They sit at
  /// the edge of what a body can have, so every real reading fits.
  static const double minBodyFatPercent = 3;
  static const double maxBodyFatPercent = 75;

  static bool isValidBodyFatPercent(double percent) =>
      percent >= minBodyFatPercent && percent <= maxBodyFatPercent;

  /// The weekly weight-goal pace in kg the Profile dialog offers. A backup
  /// with a pace outside it is rejected (#1395).
  static const double minWeeklyWeightGoalKg = -1.0;
  static const double maxWeeklyWeightGoalKg = 1.0;

  /// Soft floor below which a computed daily kcal goal is flagged as low
  /// enough that the app surfaces a non-blocking warning encouraging the
  /// user to consult a professional. Aligned with the commonly-cited
  /// minimums for sustained healthy intake (≈1500 kcal for adults with a
  /// testosterone-typical hormonal profile, ≈1200 kcal otherwise). These
  /// are the figures Harvard Health publishes for safe calorie counting:
  /// https://www.health.harvard.edu/healthy-aging-and-longevity/calorie-counting-made-easy
  /// Non-binary users on the averaged midpoint, or who have not yet chosen
  /// a calories profile, use the lower (female) floor because the averaged
  /// TDEE is itself a midpoint and the lower bound sits more naturally
  /// beside it.
  static const double minRecommendedDailyKcalMale = 1500;
  static const double minRecommendedDailyKcalFemale = 1200;

  /// The range a fixed daily kcal goal (#671) can be set to. Wide on
  /// purpose: the goal is the user's call, and a value below
  /// [minRecommendedDailyKcalMale] / [minRecommendedDailyKcalFemale] still
  /// gets the soft low-kcal warning on Home. The ends only keep out typos
  /// such as a missing or doubled digit.
  static const double minFixedDailyKcalGoal = 500;
  static const double maxFixedDailyKcalGoal = 10000;

  /// The calorie targets a weekday schedule can hold (#749). A stored value
  /// outside them is treated as damaged and ignored. They are wider than
  /// what can be entered: the recommended minimum above also applies to a
  /// scheduled day, see `CalorieGoalCalc.effectiveScheduledKcalTarget`.
  static const int minStoredWeekdayKcalTarget = 500;
  static const int maxWeekdayKcalTarget = 10000;

  static const bool cmAllowDecimalPlaces = false;
  static const bool feetAllowDecimalPlaces = true;
  static const bool kgAllowDecimalPlaces = true;
  static const bool lbsAllowDecimalPlaces = true;

  static final RegExp cmRegExp =
      cmAllowDecimalPlaces ? RegExp(r'^[0-9]+([.,][0-9])?$') : RegExp(r'^[0-9]+$');
  static final RegExp feetRegExp =
      feetAllowDecimalPlaces ? RegExp(r'^[0-9]+([.,][0-9])?$') : RegExp(r'^[0-9]+$');
  static final RegExp kgRegExp =
      kgAllowDecimalPlaces ? RegExp(r'^[0-9]+([.,][0-9])?$') : RegExp(r'^[0-9]+$');
  static final RegExp lbsRegExp =
      lbsAllowDecimalPlaces ? RegExp(r'^[0-9]+([.,][0-9])?$') : RegExp(r'^[0-9]+$');

  static final double maxHeightInFeet = UnitCalc.cmToFeet(maxHeight);
  static final double minHeightInFeet = UnitCalc.cmToFeet(minHeight);
  static final double maxWeightInLbs = UnitCalc.kgToLbs(maxWeight);
  static final double minWeightInLbs = UnitCalc.kgToLbs(minWeight);
}