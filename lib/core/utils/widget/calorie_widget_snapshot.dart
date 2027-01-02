import 'dart:convert';
import 'dart:math' as math;

import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_nutrients.dart';

/// The macro rows the widget shows under the ring, in grams. Grams are
/// what the home screen itself displays, and the macro goals already
/// arrive in grams (`GetMacroGoalUsecase`), so no unit conversion is
/// stored. The percentages are computed by the reader, not here.
class CalorieWidgetMacros {
  final int proteinIntakeG;
  final int proteinGoalG;
  final int carbsIntakeG;
  final int carbsGoalG;
  final int fatsIntakeG;
  final int fatsGoalG;

  /// True for the protein alone, while carbs and fat are hidden (#1312).
  /// Their figures are zero here and are not written.
  final bool proteinOnly;

  const CalorieWidgetMacros({
    required this.proteinIntakeG,
    required this.proteinGoalG,
    required this.carbsIntakeG,
    required this.carbsGoalG,
    required this.fatsIntakeG,
    required this.fatsGoalG,
  }) : proteinOnly = false;

  const CalorieWidgetMacros.protein({
    required this.proteinIntakeG,
    required this.proteinGoalG,
  }) : carbsIntakeG = 0,
       carbsGoalG = 0,
       fatsIntakeG = 0,
       fatsGoalG = 0,
       proteinOnly = true;

  CalorieWidgetMacros withoutCarbsAndFat() => CalorieWidgetMacros.protein(
    proteinIntakeG: proteinIntakeG,
    proteinGoalG: proteinGoalG,
  );

  /// One value is one write ([CalorieWidgetSnapshot.storageKey]), so a
  /// reader either sees all the rows or none of them.
  Map<String, Object> toJson() => {
    'protein': {'g': proteinIntakeG, 'goalG': proteinGoalG},
    if (!proteinOnly) ...{
      'carbs': {'g': carbsIntakeG, 'goalG': carbsGoalG},
      'fat': {'g': fatsIntakeG, 'goalG': fatsGoalG},
    },
  };

  /// Reads the shape [toJson] wrote; older snapshots without a `macros`
  /// key read as null, so a reader falls back to the ring alone.
  static CalorieWidgetMacros? fromJson(Object? value) {
    if (value is! Map<String, Object?>) return null;
    Map<String, Object?>? row(String name) {
      final row = value[name];
      return row is Map<String, Object?> ? row : null;
    }

    final protein = row('protein');
    final carbs = row('carbs');
    final fat = row('fat');
    if (protein == null) return null;
    if (value['carbs'] == null && value['fat'] == null) {
      return CalorieWidgetMacros.protein(
        proteinIntakeG: _nonNegative(protein['g']),
        proteinGoalG: _nonNegative(protein['goalG']),
      );
    }
    if (carbs == null || fat == null) return null;
    return CalorieWidgetMacros(
      proteinIntakeG: _nonNegative(protein['g']),
      proteinGoalG: _nonNegative(protein['goalG']),
      carbsIntakeG: _nonNegative(carbs['g']),
      carbsGoalG: _nonNegative(carbs['goalG']),
      fatsIntakeG: _nonNegative(fat['g']),
      fatsGoalG: _nonNegative(fat['goalG']),
    );
  }

  static int _nonNegative(Object? value) {
    final number = value is num ? value : 0;
    if (number.isNegative || !number.isFinite) return 0;
    return number.round();
  }

  @override
  bool operator ==(Object other) =>
      other is CalorieWidgetMacros &&
      other.proteinIntakeG == proteinIntakeG &&
      other.proteinGoalG == proteinGoalG &&
      other.carbsIntakeG == carbsIntakeG &&
      other.carbsGoalG == carbsGoalG &&
      other.fatsIntakeG == fatsIntakeG &&
      other.fatsGoalG == fatsGoalG &&
      other.proteinOnly == proteinOnly;

  @override
  int get hashCode => Object.hash(
        proteinIntakeG,
        proteinGoalG,
        carbsIntakeG,
        carbsGoalG,
        fatsIntakeG,
        fatsGoalG,
        proteinOnly,
      );
}

/// Today's water for the one-row widget, in millilitres. Millilitres are
/// what the app stores. The in-app fluid-ounce preference is not applied
/// here, just as the kilojoule preference is not applied to the calories.
class CalorieWidgetWater {
  final int intakeMl;
  final int goalMl;

  const CalorieWidgetWater({required this.intakeMl, required this.goalMl});

  Map<String, Object> toJson() => {'ml': intakeMl, 'goalMl': goalMl};

  /// Reads the shape [toJson] wrote. A snapshot from an older app has no
  /// `water` key and reads as null, as does anything that is not a map of
  /// two numbers.
  static CalorieWidgetWater? fromJson(Object? value) {
    if (value is! Map<String, Object?>) return null;
    final intake = value['ml'];
    final goal = value['goalMl'];
    if (intake is! num || goal is! num) return null;
    if (!intake.isFinite || !goal.isFinite) return null;
    return CalorieWidgetWater(
      intakeMl: math.max(intake.round(), 0),
      goalMl: math.max(goal.round(), 0),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CalorieWidgetWater &&
      other.intakeMl == intakeMl &&
      other.goalMl == goalMl;

  @override
  int get hashCode => Object.hash(intakeMl, goalMl);
}

class CalorieWidgetSnapshot {
  /// Today's calorie figures for the iOS and Android home-screen widgets.
  ///
  /// The widget cannot open the encrypted Hive database, so the app writes
  /// this snapshot into the shared App Group (iOS) or the plugin's shared
  /// preferences (Android) whenever Home finishes loading. Kilocalories
  /// are the stored unit. The in-app kilojoule display preference is not
  /// applied here.

  static const appGroupId = 'group.com.opennutritracker.ont.opennutritracker';
  static const developAppGroupId =
      'group.com.opennutritracker.ont.opennutritracker.develop';
  static const iosWidgetKind = 'CalorieProgressWidget';

  /// The one-row calories, macros and water widget (iOS, medium size).
  /// It reads the same [storageKey] value as the ring widget.
  static const nutritionRowIosWidgetKind = 'NutritionRowWidget';

  /// The small macros widget and the small water widget (iOS, 2x2). Both
  /// read the same [storageKey] value as the other widgets.
  static const macrosSmallIosWidgetKind = 'MacrosSmallWidget';
  static const waterSmallIosWidgetKind = 'WaterSmallWidget';

  /// The Android `AppWidgetProvider`, as its fully qualified source class
  /// name. The plugin's `androidName` would resolve against the running
  /// application id instead, which carries the develop flavour's `.develop`
  /// suffix while the class does not — so the qualified name is what is
  /// passed, and it is identical for both flavours.
  static const androidWidgetQualifiedName =
      'com.opennutritracker.ont.opennutritracker.CalorieWidgetProvider';

  /// The App Group key the snapshot lives under: the figures and the
  /// labels that describe them, as one JSON string. One key is one platform
  /// write, so the extension reads either the old snapshot or the new one,
  /// never a mix of the two.
  static const storageKey = 'ont_calorie_snapshot';

  /// Whether there are calorie figures: false without a calorie goal and
  /// while [figuresHidden].
  final bool hasData;
  final String dayId;
  final int offsetMinutes;
  final int consumedKcal;
  final int goalKcal;

  /// Null when Home had no macro figures or no calorie goal. The protein
  /// alone while [figuresHidden].
  final CalorieWidgetMacros? macros;

  /// True while the user hides calories, carbs and fat (#1312). None of
  /// those is written then, so nothing hidden is left in the shared storage
  /// and the calorie widget shows its placeholder. Protein, water and the
  /// nutrients are not hidden and are written, see `showsEnergyAndMacros`.
  final bool figuresHidden;

  /// Null when Home had no water figures, or when the water goal is zero or
  /// less. Does not depend on [hasData].
  final CalorieWidgetWater? water;

  /// The panel nutrients the person has not hidden, for the nutrient
  /// widget. Does not depend on [hasData].
  final List<CalorieWidgetNutrient> nutrients;

  /// False while activity tracking is off in Settings, which takes the
  /// activity button off the Android widget (#832).
  final bool showsActivityTracking;

  const CalorieWidgetSnapshot({
    required this.hasData,
    required this.dayId,
    required this.offsetMinutes,
    required this.consumedKcal,
    required this.goalKcal,
    this.macros,
    this.figuresHidden = false,
    this.water,
    this.nutrients = const [],
    this.showsActivityTracking = true,
  });

  /// Builds the snapshot Home should publish.
  ///
  /// [consumedKcal] is today's supplied intake and [goalKcal] is the
  /// daily goal, both already computed by Home. A goal of zero, or a
  /// negative goal, means there is no profile figure to show.
  ///
  /// [logicalDay] is the day the figures were read for. Home passes the
  /// one its load started on, so a load that crosses the day boundary does
  /// not stamp the old day's figures with the new day. Without it, the
  /// logical day of [now] is used.
  factory CalorieWidgetSnapshot.fromHome({
    required double consumedKcal,
    required double goalKcal,
    required int offsetMinutes,
    CalorieWidgetMacros? macros,
    bool figuresHidden = false,
    CalorieWidgetWater? water,
    List<CalorieWidgetNutrient> nutrients = const [],
    bool showsActivityTracking = true,
    DateTime? logicalDay,
    DateTime? now,
  }) {
    final offset = sanitiseOffsetMinutes(offsetMinutes);
    final day =
        logicalDay ??
        DayBoundaryCalc.logicalDayOfMinutes(now ?? DateTime.now(), offset);
    final goal = goalKcal.round();
    final hasData = goal > 0 && !figuresHidden;
    return CalorieWidgetSnapshot(
      hasData: hasData,
      dayId: formatDayId(day),
      offsetMinutes: offset,
      consumedKcal: hasData ? consumedKcal.round() : 0,
      goalKcal: hasData ? goal : 0,
      macros: hasData
          ? macros
          : figuresHidden
          ? macros?.withoutCarbsAndFat()
          : null,
      figuresHidden: figuresHidden,
      water: water != null && water.goalMl > 0 ? water : null,
      nutrients: nutrients,
      showsActivityTracking: showsActivityTracking,
    );
  }

  /// True when this snapshot still belongs to the logical day of [moment].
  bool isCurrentAt(DateTime moment) {
    if (!hasData || dayId.isEmpty) return false;
    final logicalDay = DayBoundaryCalc.logicalDayOfMinutes(
      moment,
      offsetMinutes,
    );
    return dayId == formatDayId(logicalDay);
  }

  /// Wall-clock instant when this logical day ends and the widget should
  /// drop yesterday's numbers.
  DateTime nextBoundary() {
    final parts = dayId.split('-');
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final day = int.parse(parts[2]);
    // The clock time the day ends at, not midnight plus elapsed minutes:
    // `DayBoundaryCalc` reads the boundary off the clock too.
    return DateTime(year, month, day + 1, 0, offsetMinutes);
  }

  Map<String, Object> toJson() => {
    'hasData': hasData,
    'day': dayId,
    'offsetMinutes': offsetMinutes,
    'consumed': consumedKcal,
    'goal': goalKcal,
    // Omitted rather than null, so older readers (the iOS extension
    // today) decode the same snapshot without knowing about it.
    if (macros != null) 'macros': macros!.toJson(),
    if (water != null) 'water': water!.toJson(),
    if (nutrients.isNotEmpty)
      'nutrients': [for (final nutrient in nutrients) nutrient.toJson()],
    // Only when off: a snapshot of an older version has no such key.
    if (!showsActivityTracking) 'activityTracking': false,
  };

  /// The value stored under [storageKey]: this snapshot with the figure
  /// labels in [labels].
  String encode(CalorieWidgetLabels labels) =>
      jsonEncode({...toJson(), 'labels': labels.figureJson()});

  /// The App Group for the build with [bundleId]. The develop flavour has
  /// its own bundle id and its own group, so a develop install next to the
  /// App Store build can never overwrite or clear that build's widget. It
  /// must agree with `ONT_APP_GROUP_ID` in the Xcode project.
  static String appGroupIdFor(String bundleId) =>
      bundleId.endsWith('.develop') ? developAppGroupId : appGroupId;

  static int sanitiseOffsetMinutes(int offsetMinutes) {
    if (offsetMinutes < 0 || offsetMinutes >= 24 * 60) return 0;
    return offsetMinutes;
  }

  static String formatDayId(DateTime day) {
    final year = day.year.toString().padLeft(4, '0');
    final month = day.month.toString().padLeft(2, '0');
    final dayOfMonth = day.day.toString().padLeft(2, '0');
    return '$year-$month-$dayOfMonth';
  }
}
