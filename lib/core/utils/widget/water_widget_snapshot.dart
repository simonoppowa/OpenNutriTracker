import 'dart:convert';

import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/features/home/presentation/widgets/log_water_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Today's water for the Android water widget (#532).
///
/// Kept apart from [CalorieWidgetSnapshot]: that one is empty without a
/// calorie goal, and water must not disappear with the calories.
///
/// The provider (`WaterWidgetProvider.kt`) cannot read the generated
/// strings or the unit setting, so the texts are written here. The total is
/// its own sum of [intakeMl] and what was tapped since (`WaterWidgetQueue`).
/// Everything else is logged in the app, and opening the app rewrites this,
/// so a later day than [dayId] starts at 0.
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

  /// Whom the widget logs for. Null leaves out its add button.
  final String? profileId;

  const WaterWidgetSnapshot({
    required this.dayId,
    required this.offsetMinutes,
    required this.intakeMl,
    required this.goalMl,
    required this.usesFluidOunces,
    this.profileId,
  });

  /// [logicalDay] is the day the water was read for, not the one the load
  /// finishes in.
  factory WaterWidgetSnapshot.fromHome({
    required int intakeMl,
    required int goalMl,
    required int offsetMinutes,
    required DateTime logicalDay,
    required bool usesFluidOunces,
    String? profileId,
  }) => WaterWidgetSnapshot(
    dayId: CalorieWidgetSnapshot.formatDayId(logicalDay),
    offsetMinutes: CalorieWidgetSnapshot.sanitiseOffsetMinutes(offsetMinutes),
    intakeMl: intakeMl < 0 ? 0 : intakeMl,
    goalMl: goalMl < 0 ? 0 : goalMl,
    usesFluidOunces: usesFluidOunces,
    profileId: profileId,
  );

  /// What one tap on the widget's button logs: the amount "Log water intake"
  /// starts on, 250 ml or a cup.
  int get addMl => usesFluidOunces
      ? UnitCalc.flOzToMl(LogWaterDialog.sliderDefaultFlOz.toDouble()).round()
      : LogWaterDialog.sliderDefaultMl;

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
        profileId: switch (json['profile']) {
          final String id => id,
          _ => null,
        },
      );
    }
    return null;
  }

  /// Stands for the total in the spoken text, which the provider fills in.
  static const amountPlaceholder = '{amount}';

  /// The value under [storageKey]. One value is one platform write, so the
  /// provider never reads figures beside another figure's texts.
  String encode(S s) {
    final goal = goalMl > 0 ? _volume(s, goalMl) : null;
    return jsonEncode({
      'day': dayId,
      'offsetMinutes': offsetMinutes,
      'ml': intakeMl,
      'goalMl': goalMl,
      'flOz': usesFluidOunces,
      'mlPerUnit': usesFluidOunces ? UnitCalc.flOzToMl(1) : 1,
      if (profileId != null) ...{'profile': profileId, 'addMl': addMl},
      'texts': {
        'unit': usesFluidOunces ? s.flOzUnit : s.mlLabel,
        'goal': goal == null ? '' : s.calorieWidgetGoalLabel(goal),
        'accessibility': goal == null
            ? s.waterWidgetAccessibilityNoGoalLabel(amountPlaceholder)
            : s.waterWidgetAccessibilityLabel(amountPlaceholder, goal),
        if (profileId != null) ...{
          'add': '+${_volume(s, addMl)}',
          'addAccessibility': usesFluidOunces
              ? s.logWaterAmountLabelFlOz(LogWaterDialog.sliderDefaultFlOz)
              : s.logWaterAmountLabel(addMl),
        },
      },
    });
  }

  static String encodeLabels(S s) => jsonEncode({
    'title': s.trendsWaterLabel,
    'openApp': s.calorieWidgetOpenAppHint,
  });

  /// Rounded as the water chip on Home rounds it.
  String _volume(S s, int ml) => usesFluidOunces
      ? '${UnitCalc.mlToFlOz(ml.toDouble()).round()} ${s.flOzUnit}'
      : '$ml ${s.mlLabel}';
}
