import 'package:flutter/cupertino.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/generated/l10n.dart';

class UnitCalc {
  /// Thermochemical factor used by Open Food Facts, the USDA Food Data
  /// Central, and EU food labelling regulations to convert between kcal
  /// and kJ. Stored energy values are always kcal.
  static const double kcalToKjFactor = 4.184;

  /// 1 Wh = 3600 J, and 1 kcal = 4184 J.
  static const double kcalToWhFactor = 4184 / 3600;

  static double kcalToKj(double kcal) {
    return kcal * kcalToKjFactor;
  }

  static double kjToKcal(double kj) {
    return kj / kcalToKjFactor;
  }

  /// Converts kilocalories to watt-hours.
  static double kcalToWh(double kcal) {
    return kcal * kcalToWhFactor;
  }

  /// Converts watt-hours to kilocalories.
  static double whToKcal(double wh) {
    return wh / kcalToWhFactor;
  }

  /// Converts kilojoules to watt-hours.
  static double kjToWh(double kj) {
    return kj / 3.6;
  }

  /// Converts watt-hours to kilojoules.
  static double whToKj(double wh) {
    return wh * 3.6;
  }

  static double cmToInches(double cm) {
    return cm / 2.54;
  }

  static double inchesToCm(double inches) {
    return inches * 2.54;
  }

  /// Converts centimeters to feet and rounds the result.
  static double cmToFeet(double cm) {
    return (cm / 30.48).roundToPrecision(2);
  }

  /// Converts feet to centimeters and rounds the result.
  static double feetToCm(double feet) {
    return (feet * 30.48).roundToDouble();
  }

  /// Splits a centimetre height into whole feet and whole inches.
  static (int feet, int inches) cmToFeetInches(double cm) {
    final totalInches = cm / 2.54;
    var feet = totalInches ~/ 12;
    var inches = (totalInches - feet * 12).round();
    if (inches >= 12) {
      feet += 1;
      inches = 0;
    }
    return (feet, inches);
  }

  /// Combines feet and inches back into centimetres.
  static double feetInchesToCm(int feet, int inches) {
    return ((feet * 12 + inches) * 2.54).roundToDouble();
  }

  /// Keeps one decimal place.
  static double kgToLbs(double kg) {
    return double.parse((kg * 2.20462).toStringAsFixed(1));
  }

  /// Preserves two decimal places.
  static double lbsToKg(double lbs) {
    return double.parse((lbs / 2.20462).toStringAsFixed(2));
  }

  /// Splits a kilogram weight into whole stones and remaining pounds.
  static (int stones, double pounds) kgToStLb(
    double kg, {
    int poundsDecimals = 2,
  }) {
    final totalLbs = kg * 2.20462;
    var stones = totalLbs ~/ 14;
    var pounds = double.parse(
      (totalLbs - stones * 14).toStringAsFixed(poundsDecimals),
    );
    if (pounds >= 14.0) {
      stones += 1;
      pounds = 0.0;
    }
    return (stones, pounds);
  }

  /// Combines stones and pounds back into kilograms.
  static double stLbToKg(int stones, double pounds) {
    return double.parse(((stones * 14 + pounds) / 2.20462).toStringAsFixed(2));
  }

  static double gToOz(double g) {
    return g / 28.3495;
  }

  static double ozToG(double oz) {
    return oz * 28.3495;
  }

  static double mlToFlOz(double ml) {
    return ml / 29.5735;
  }

  static double flOzToMl(double flOz) {
    return flOz * 29.5735;
  }

  static double metricToImperialValue(double metricValue, String unit) {
    switch (unit) {
      case 'g':
        return gToOz(metricValue);
      case 'ml':
        return mlToFlOz(metricValue);
      default:
        return metricValue;
    }
  }

  static double imperialToMetricValue(double imperialValue, String unit) {
    switch (unit) {
      case 'oz':
        return ozToG(imperialValue);
      case 'fl oz' || 'fl.oz':
        return flOzToMl(imperialValue);
      default:
        return imperialValue;
    }
  }

  static String metricToImperialUnit(BuildContext context, String unit) {
    switch (unit) {
      case 'g':
        return S.of(context).ozUnit;
      case 'ml':
        return S.of(context).flOzUnit;
      default:
        return unit;
    }
  }

  static String imperialToMetricUnit(BuildContext context, String unit) {
    switch (unit) {
      case 'oz':
        return S.of(context).gramUnit;
      case 'fl oz' || 'fl.oz':
        return S.of(context).milliliterUnit;
      default:
        return unit;
    }
  }
}
