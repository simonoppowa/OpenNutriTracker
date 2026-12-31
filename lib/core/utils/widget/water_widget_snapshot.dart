import 'dart:convert';

import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Today's water for the Android water widget (#532).
///
/// Kept apart from [CalorieWidgetSnapshot]: that one is empty without a
/// calorie goal, and water must not disappear with the calories.
///
/// The provider (`WaterWidgetProvider.kt`) cannot read the generated
/// strings or the unit setting, so every text it shows is written here,
/// including the one for the next day. All water is logged in the app, and
/// opening the app rewrites this, so a later day than [dayId] starts at 0.
class WaterWidgetSnapshot {
  static const storageKey = 'ont_water_snapshot';

  /// The texts that depend only on the language. A wipe keeps them, so the
  /// placeholder it leads to stays translated.
  static const labelsStorageKey = 'ont_water_labels';

  /// The fully qualified class name, for the reason given at
  /// [CalorieWidgetSnapshot.androidWidgetQualifiedName].
  static const androidWidgetQualifiedName =
      'com.opennutritracker.ont.opennutritracker.WaterWidgetProvider';

  final String dayId;
  final int offsetMinutes;
  final int intakeMl;

  /// Zero when there is no goal to measure against.
  final int goalMl;
  final bool usesFluidOunces;

  const WaterWidgetSnapshot({
    required this.dayId,
    required this.offsetMinutes,
    required this.intakeMl,
    required this.goalMl,
    required this.usesFluidOunces,
  });

  /// [logicalDay] is the day the water was read for, not the one the load
  /// finishes in.
  factory WaterWidgetSnapshot.fromHome({
    required int intakeMl,
    required int goalMl,
    required int offsetMinutes,
    required DateTime logicalDay,
    required bool usesFluidOunces,
  }) => WaterWidgetSnapshot(
    dayId: CalorieWidgetSnapshot.formatDayId(logicalDay),
    offsetMinutes: CalorieWidgetSnapshot.sanitiseOffsetMinutes(offsetMinutes),
    intakeMl: intakeMl < 0 ? 0 : intakeMl,
    goalMl: goalMl < 0 ? 0 : goalMl,
    usesFluidOunces: usesFluidOunces,
  );

  /// Reads what [encode] wrote. Null for anything else.
  static WaterWidgetSnapshot? decode(String? value) {
    if (value == null) return null;
    final Object? json;
    try {
      json = jsonDecode(value);
    } on FormatException {
      return null;
    }
    if (json case {
      'day': final String day,
      'offsetMinutes': final int offsetMinutes,
      'ml': final int ml,
      'goalMl': final int goalMl,
      'flOz': final bool flOz,
    }) {
      return WaterWidgetSnapshot(
        dayId: day,
        offsetMinutes: offsetMinutes,
        intakeMl: ml,
        goalMl: goalMl,
        usesFluidOunces: flOz,
      );
    }
    return null;
  }

  /// The value under [storageKey]. One value is one platform write, so the
  /// provider never reads figures beside another figure's texts.
  String encode(S s) => jsonEncode({
    'day': dayId,
    'offsetMinutes': offsetMinutes,
    'ml': intakeMl,
    'goalMl': goalMl,
    'flOz': usesFluidOunces,
    'texts': _texts(s, intakeMl),
    'nextDayTexts': _texts(s, 0),
  });

  static String encodeLabels(S s) => jsonEncode({
    'title': s.trendsWaterLabel,
    'openApp': s.calorieWidgetOpenAppHint,
  });

  Map<String, String> _texts(S s, int ml) {
    final amount = _volume(s, ml);
    final goal = goalMl > 0 ? _volume(s, goalMl) : null;
    return {
      'amount': amount,
      'goal': goal == null ? '' : s.calorieWidgetGoalLabel(goal),
      'accessibility': goal == null
          ? s.waterWidgetAccessibilityNoGoalLabel(amount)
          : s.waterWidgetAccessibilityLabel(amount, goal),
    };
  }

  /// Rounded as the water chip on Home rounds it.
  String _volume(S s, int ml) => usesFluidOunces
      ? '${UnitCalc.mlToFlOz(ml.toDouble()).round()} ${s.flOzUnit}'
      : '$ml ${s.mlLabel}';
}
