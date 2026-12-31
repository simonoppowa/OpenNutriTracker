import 'dart:math' as math;

import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';

class ValueValidator {
  static String? heightStringValidator(
    String? value,
    String wrongHeightLabel, {
    bool isImperial = false,
  }) {
    if (value == null) return wrongHeightLabel;
    if (isImperial) {
      if (value.isEmpty || !Ranges.feetRegExp.hasMatch(value)) {
        return wrongHeightLabel;
      }
    } else {
      if (value.isEmpty || !Ranges.cmRegExp.hasMatch(value)) {
        return wrongHeightLabel;
      }
    }
    return null;
  }

  static String? weightStringValidator(
    String? value,
    String wrongWeightLabel, {
    bool isImperial = false,
  }) {
    if (value == null) return wrongWeightLabel;
    if (isImperial) {
      if (value.isEmpty || !Ranges.lbsRegExp.hasMatch(value)) {
        return wrongWeightLabel;
      }
    } else {
      if (value.isEmpty || !Ranges.kgRegExp.hasMatch(value)) {
        return wrongWeightLabel;
      }
    }
    return null;
  }

  static double? parseHeightInCm(double? height, {bool isImperial = false}) {
    if (height == null) return null;
    final belowMin =
        isImperial ? height < Ranges.minHeightInFeet : height < Ranges.minHeight;
    final aboveMax =
        isImperial ? height > Ranges.maxHeightInFeet : height > Ranges.maxHeight;
    if (belowMin || aboveMax) return null;
    return isImperial ? UnitCalc.feetToCm(height) : height;
  }

  static double? parseWeightInKg(double? weight, {bool isImperial = false}) {
    if (weight == null) return null;
    final belowMin =
        isImperial ? weight < Ranges.minWeightInLbs : weight < Ranges.minWeight;
    final aboveMax =
        isImperial ? weight > Ranges.maxWeightInLbs : weight > Ranges.maxWeight;
    if (belowMin || aboveMax) return null;
    return isImperial ? UnitCalc.lbsToKg(weight) : weight;
  }

  /// Combines a feet + inches entry into a bounds-checked centimetre value.
  /// Returns null when the parts are missing or the combined height falls
  /// outside the same cm range the metric path uses.
  static double? parseFeetInchesHeightInCm(int? feet, double? inches) {
    if (feet == null || inches == null) return null;
    if (feet < 0 || inches < 0) return null;
    final cm = UnitCalc.feetInchesToCm(feet, inches.round());
    if (cm < Ranges.minHeight || cm > Ranges.maxHeight) return null;
    return cm;
  }

  /// Combines a stones + pounds entry into a bounds-checked kilogram value.
  /// Returns null when the parts are missing or the combined weight falls
  /// outside the same kg range the kg/lb paths use. Pounds are taken modulo a
  /// stone is NOT enforced here — a user typing "0 st 200 lb" still resolves to
  /// a valid weight, the bounds check is what guards the extremes.
  static double? parseStLbWeightInKg(int? stones, double? pounds) {
    if (stones == null || pounds == null) return null;
    if (stones < 0 || pounds < 0) return null;
    final kg = UnitCalc.stLbToKg(stones, pounds);
    if (kg < Ranges.minWeight || kg > Ranges.maxWeight) return null;
    return kg;
  }

  /// Whether a height that already passed the hard bounds is also ordinary
  /// enough to accept without asking. Out-of-band values are still allowed;
  /// the caller confirms them with the user first.
  static bool isPlausibleHeightCm(double heightCm) =>
      heightCm >= Ranges.plausibleMinHeight &&
      heightCm <= Ranges.plausibleMaxHeight;

  /// Weight counterpart of [isPlausibleHeightCm].
  static bool isPlausibleWeightKg(double weightKg) =>
      weightKg >= Ranges.plausibleMinWeight &&
      weightKg <= Ranges.plausibleMaxWeight;

  static DateTime getFirstDate({DateTime? now}) =>
      (now ?? DateTime.now()).subtract(Ranges.maxAge);

  /// The same calendar day [years] earlier, with Feb 29 pulled back to Feb 28
  /// when the target year isn't a leap year. Dart would otherwise roll that
  /// date forward to Mar 1, which on a leap day would push the boundary a day
  /// past the birthday [ageInYears] counts from.
  static DateTime _yearsBefore(DateTime date, int years) {
    final year = date.year - years;
    final lastDayOfMonth = DateTime(year, date.month + 1, 0).day;
    final day = date.day <= lastDayOfMonth ? date.day : lastDayOfMonth;
    return DateTime(year, date.month, day);
  }

  /// Latest full birthday the app accepts, [Ranges.minAgeYears] before today.
  /// Only profiles from before #1313 have one; new ones give a year, see
  /// [getLastBirthYear]. Walks the calendar so leap years can't drift the
  /// boundary.
  static DateTime getLastDate({DateTime? now}) =>
      _yearsBefore(now ?? DateTime.now(), Ranges.minAgeYears);

  /// The date stored for someone who gives only their year of birth (#1313):
  /// the middle of it.
  ///
  /// The age then differs from the real one on a quarter of all days, by one
  /// year, as often too old as too young. From 1 January it would be half of
  /// all days and always too old. A date in July also keeps its year when the
  /// phone moves to another time zone; midnight on 1 January does not.
  static DateTime birthdayFromYear(int year) =>
      DateTime(year, DateTime.july, 1);

  /// Earliest year of birth on offer: every date [getFirstDate] accepts is in
  /// it or after it.
  static int getFirstBirthYear({DateTime? now}) => getFirstDate(now: now).year;

  /// Latest year of birth on offer. Everyone born in it has turned
  /// [Ranges.minAgeYears], whatever their month. People born the year after
  /// are a mix of 12 and 13 until New Year, and the year alone cannot tell
  /// them apart, so that year is not offered.
  static int getLastBirthYear({DateTime? now}) =>
      (now ?? DateTime.now()).year - Ranges.minAgeYears - 1;

  /// Where the year picker opens when the user hasn't chosen yet. 30 years
  /// back sits near the middle of the plausible range, the shortest average
  /// travel to a real answer.
  static int getInitialBirthYear({DateTime? now}) =>
      (now ?? DateTime.now()).year - 30;

  /// Completed years between [birthday] and today, counted on the calendar
  /// (a birthday that hasn't come round yet this year doesn't count). 0 for a
  /// birthday in the future.
  ///
  /// Today is the phone's date, not the diary's: "day starts at" moves meals
  /// to another day, not a birthday. A 29 February birthday counts from
  /// 1 March in a year without one.
  static int ageInYears(DateTime birthday, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final born = _birthDate(birthday);
    var age = today.year - born.year;
    final hadBirthdayThisYear =
        today.month > born.month ||
        (today.month == born.month && today.day >= born.day);
    if (!hadBirthdayThisYear) age--;
    return math.max(0, age);
  }

  /// The date [birthday] was entered as. It is stored as a moment, midnight
  /// where the phone was then, so further west it reads as the evening
  /// before. The nearest midnight undoes a move of less than 12 hours.
  static DateTime _birthDate(DateTime birthday) => DateTime.utc(
    birthday.year,
    birthday.month,
    birthday.day,
    birthday.hour + 12,
  );

  /// Whether someone with this exact birthday is too young for the adult
  /// equations. The onboarding notice knows only the year and asks
  /// [mayBeUnderAdultAge].
  static bool isUnderAdultAge(DateTime birthday, {DateTime? now}) =>
      ageInYears(birthday, now: now) < Ranges.adultEquationAgeYears;

  /// [isUnderAdultAge] for a year of birth: true when anyone born in it still
  /// is, so the notice reaches every 18-year-old and some who are 19.
  static bool mayBeUnderAdultAge(int birthYear, {DateTime? now}) =>
      isUnderAdultAge(DateTime(birthYear, DateTime.december, 31), now: now);
}
