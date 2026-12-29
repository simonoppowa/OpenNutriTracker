import 'dart:math';

import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';

class BMICalc {
  /// Lower edge of the WHO healthy band.
  static const double healthyBmiMin = 18.5;

  /// Upper edge of the WHO healthy band. The classification below treats
  /// anything under 25.0 as healthy; 24.9 is that same boundary expressed
  /// inclusively, which is how the band is usually quoted and what the
  /// onboarding suggestion shows.
  static const double healthyBmiMaxInclusive = 24.9;

  /// Where pre-obesity starts, the exclusive form of the boundary above.
  static const double preObesityBmiFloor = 25.0;

  ///
  /// Returns BMI from given UserEntity
  /// BMI = m / l²
  /// m = mass in kg, l = height in m
  ///
  /// Null when the user hasn't entered one of them (#1754)
  static double? getBMI(UserEntity user) {
    final UserEntity(:heightCM, :weightKG) = user;
    if (heightCM == null || weightKG == null) return null;
    return weightKG / pow(heightCM / 100, 2);
  }

  /// Returns Nutritional Status from given BMI value
  /// https://www.who.int/europe/news-room/fact-sheets/item/a-healthy-lifestyle---who-recommendations
  static UserNutritionalStatus getNutritionalStatus(double bmi) {
    // Absorbs floating-point error: 64 kg at 160 cm is exactly 25 but divides
    // to 24.999999999999996, which would land in the category below.
    bmi = (bmi * 1e9).roundToDouble() / 1e9;
    UserNutritionalStatus nutritionalStatus;
    if (bmi < healthyBmiMin) {
      nutritionalStatus = UserNutritionalStatus.underWeight;
    } else if (bmi < preObesityBmiFloor) {
      nutritionalStatus = UserNutritionalStatus.normalWeight;
    } else if (bmi < 30.0) {
      nutritionalStatus = UserNutritionalStatus.preObesity;
    } else if (bmi < 35.0) {
      nutritionalStatus = UserNutritionalStatus.obesityClassI;
    } else if (bmi < 40.0) {
      nutritionalStatus = UserNutritionalStatus.obesityClassII;
    } else {
      nutritionalStatus = UserNutritionalStatus.obesityClassIII;
    }
    return nutritionalStatus;
  }
}
