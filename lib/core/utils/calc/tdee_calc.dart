import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/utils/calc/pal_calc.dart';

class TDEECalc {
  /// The TDEE of [userEntity] by the equation chosen in Settings (#1311).
  /// Null as long as body data is missing (#1754).
  static double? getTDEEKcal(
    UserEntity userEntity, {
    EnergyEquationEntity equation = EnergyEquationEntity.defaultEquation,
  }) {
    switch (equation) {
      case EnergyEquationEntity.iom2005:
        return getTDEEKcalIOM2005(userEntity);
      case EnergyEquationEntity.mifflinStJeor:
        return getTDEEKcalMifflinStJeor(userEntity);
    }
  }

  /// Returns the total daily energy expenditure (TDEE) of given userEntity
  /// based on 2005 IOM equation
  ///
  /// Institute of Medicine. 2005. Dietary Reference Intakes for Energy,
  /// Carbohydrate, Fiber, Fat, Fatty Acids, Cholesterol, Protein,
  /// and Amino Acids. (p.204)
  /// Washington, DC: The National Academies Press.
  /// https://doi.org/10.17226/10490.
  /// https://nap.nationalacademies.org/catalog/10490/dietary-reference-intakes-for-energy-carbohydrate-fiber-fat-fatty-acids-cholesterol-protein-and-amino-acids
  ///
  /// For non-binary users without an explicit hormone profile, the result is
  /// the mean of the male / female reference outputs. This is a comfort and
  /// privacy choice rather than a statistical claim. The IOM 2005 equations
  /// are sex-stratified and there isn't a published non-binary baseline; any
  /// single default we picked would be making a claim the source data doesn't
  /// support. Averaging produces a neutral midpoint bounded by the two
  /// reference outputs, and lets a non-binary user use the app without having
  /// to disclose whether their profile is estrogen- or testosterone-dominant.
  ///
  /// Users who want a closer estimate can opt into the estrogenTypical or
  /// testosteroneTypical reference via the calorie-profile setting; either
  /// choice routes through the existing male / female formula. The kcal offset
  /// slider in Settings is available for further fine-tuning regardless of
  /// which profile is selected.
  ///
  /// Null as long as the user hasn't entered every value the equation takes
  /// (#1754).
  static double? getTDEEKcalIOM2005(UserEntity userEntity) {
    final palValue = PalCalc.getPALValueFromActivityCategory(userEntity);
    if (palValue == null) return null;
    return _forReference(
      userEntity,
      male: () => iom2005MaleReferenceKcal(userEntity, palValue),
      female: () => iom2005FemaleReferenceKcal(userEntity, palValue),
    );
  }

  /// Returns the TDEE based on the Mifflin-St Jeor equation: its resting
  /// energy expenditure times the activity level of
  /// [PalCalc.getRestingEnergyMultiplier].
  ///
  /// Mifflin MD, St Jeor ST, Hill LA, Scott BJ, Daugherty SA, Koh YO (1990).
  /// A new predictive equation for resting energy expenditure in healthy
  /// individuals. Am J Clin Nutr 51(2):241-247.
  /// https://doi.org/10.1093/ajcn/51.2.241
  ///
  /// Gender and calorie profile pick the male or female constant, or the
  /// mean of both, exactly as in [getTDEEKcalIOM2005]. The equation was
  /// derived from adults aged 19 to 78, of normal weight and with obesity,
  /// so it has no BMI branch; outside those ages it is extrapolated, as the
  /// IOM equation is below 19. See
  /// `docs/tdee-mifflin-st-jeor-verification.md`.
  ///
  /// Null under the same condition as [getTDEEKcalIOM2005].
  static double? getTDEEKcalMifflinStJeor(UserEntity userEntity) =>
      _forReference(
        userEntity,
        male: () => mifflinMaleReferenceKcal(userEntity),
        female: () => mifflinFemaleReferenceKcal(userEntity),
      );

  /// Picks the reference formula [userEntity]'s gender and calorie profile
  /// call for, or the mean of both. Shared by the equations so they cannot
  /// treat a user differently. Null without a gender, or when a formula
  /// misses a value.
  static double? _forReference(
    UserEntity userEntity, {
    required double? Function() male,
    required double? Function() female,
  }) {
    switch (userEntity.gender) {
      case null:
        return null;
      case UserGenderEntity.male:
        return male();
      case UserGenderEntity.female:
        return female();
      case UserGenderEntity.nonBinary:
        switch (userEntity.caloriesProfile ?? CaloriesProfileEntity.averaged) {
          case CaloriesProfileEntity.averaged:
            final maleKcal = male();
            final femaleKcal = female();
            if (maleKcal == null || femaleKcal == null) return null;
            return (maleKcal + femaleKcal) / 2;
          case CaloriesProfileEntity.estrogenTypical:
            return female();
          case CaloriesProfileEntity.testosteroneTypical:
            return male();
        }
    }
  }

  /// Daily energy from the male Mifflin-St Jeor equation. Public for the
  /// same reason as [iom2005MaleReferenceKcal].
  ///
  /// REE = 10 x weight [kg] + 6.25 x height [cm] - 5 x age [y] + 5
  ///
  /// Null without an age, a height, a weight or an activity level.
  static double? mifflinMaleReferenceKcal(UserEntity userEntity) =>
      _mifflinKcal(userEntity, mifflinMaleConstant);

  /// Daily energy from the female Mifflin-St Jeor equation.
  ///
  /// REE = 10 x weight [kg] + 6.25 x height [cm] - 5 x age [y] - 161
  static double? mifflinFemaleReferenceKcal(UserEntity userEntity) =>
      _mifflinKcal(userEntity, mifflinFemaleConstant);

  static const mifflinMaleConstant = 5;
  static const mifflinFemaleConstant = -161;

  static double? _mifflinKcal(UserEntity userEntity, int constant) {
    final UserEntity(:age, :heightCM, :weightKG, :pal) = userEntity;
    if (age == null || heightCM == null || weightKG == null || pal == null) {
      return null;
    }
    return (10 * weightKG + 6.25 * heightCM - 5 * age + constant) *
        PalCalc.getRestingEnergyMultiplier(pal);
  }

  /// Single-side male reference result for a given PAL value. Public so the
  /// calorie-goal transparency breakdown can show each reference side of an
  /// averaged non-binary TDEE without duplicating the coefficients.
  ///
  /// p. 204, verbatim:
  ///   TEE = 864 - (9.72 x age [y]) + PA x (14.2 x weight [kg]
  ///         + 503 x height [m])
  ///
  /// PA multiplies the weight *and* the height term. Dropping the brackets
  /// costs a non-sedentary user 109-489 kcal/day (#987); the brackets are the
  /// whole content of this expression, so keep them. See
  /// `docs/tdee-iom-2005-verification.md`.
  ///
  /// Null without an age, a height or a weight.
  static double? iom2005MaleReferenceKcal(
      UserEntity userEntity, double palValue) {
    final UserEntity(:age, :heightCM, :weightKG) = userEntity;
    if (age == null || heightCM == null || weightKG == null) return null;
    final paValue = PalCalc.getPAValueForFormula(
      palValue: palValue,
      isMaleFormula: true,
    );
    return 864 -
        9.72 * age +
        paValue * (14.2 * weightKG + 503 * (heightCM / 100));
  }

  /// Single-side female reference result for a given PAL value. See
  /// [iom2005MaleReferenceKcal] for why this is public, and for the bracket
  /// placement that #987 turned on.
  ///
  /// p. 204, verbatim:
  ///   TEE = 387 - (7.31 x age [y]) + PA x (10.9 x weight [kg]
  ///         + 660.7 x height [m])
  static double? iom2005FemaleReferenceKcal(
      UserEntity userEntity, double palValue) {
    final UserEntity(:age, :heightCM, :weightKG) = userEntity;
    if (age == null || heightCM == null || weightKG == null) return null;
    final paValue = PalCalc.getPAValueForFormula(
      palValue: palValue,
      isMaleFormula: false,
    );
    return 387 -
        7.31 * age +
        paValue * (10.9 * weightKG + 660.7 * (heightCM / 100));
  }
}
