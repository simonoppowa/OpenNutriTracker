import 'dart:convert';
import 'dart:math' as math;

import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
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

  /// False for a macro the user hides (#1312). Its figures are zero here
  /// and are not written.
  final bool showsProtein;
  final bool showsCarbs;
  final bool showsFat;

  const CalorieWidgetMacros({
    required this.proteinIntakeG,
    required this.proteinGoalG,
    required this.carbsIntakeG,
    required this.carbsGoalG,
    required this.fatsIntakeG,
    required this.fatsGoalG,
  }) : showsProtein = true,
       showsCarbs = true,
       showsFat = true;

  const CalorieWidgetMacros._some({
    required this.showsProtein,
    required this.showsCarbs,
    required this.showsFat,
    required int proteinIntakeG,
    required int proteinGoalG,
    required int carbsIntakeG,
    required int carbsGoalG,
    required int fatsIntakeG,
    required int fatsGoalG,
  }) : proteinIntakeG = showsProtein ? proteinIntakeG : 0,
       proteinGoalG = showsProtein ? proteinGoalG : 0,
       carbsIntakeG = showsCarbs ? carbsIntakeG : 0,
       carbsGoalG = showsCarbs ? carbsGoalG : 0,
       fatsIntakeG = showsFat ? fatsIntakeG : 0,
       fatsGoalG = showsFat ? fatsGoalG : 0;

  bool get showsAll => showsProtein && showsCarbs && showsFat;

  /// Only the macros in [shown], or null when that leaves none.
  CalorieWidgetMacros? only(ShownNutrients shown) => shown.showsAnyMacro
      ? CalorieWidgetMacros._some(
          showsProtein: showsProtein && shown.protein,
          showsCarbs: showsCarbs && shown.carbs,
          showsFat: showsFat && shown.fat,
          proteinIntakeG: proteinIntakeG,
          proteinGoalG: proteinGoalG,
          carbsIntakeG: carbsIntakeG,
          carbsGoalG: carbsGoalG,
          fatsIntakeG: fatsIntakeG,
          fatsGoalG: fatsGoalG,
        )
      : null;

  /// One value is one write ([CalorieWidgetSnapshot.storageKey]), so a
  /// reader either sees all the rows that are shown or none of them.
  Map<String, Object> toJson() => {
    if (showsProtein) 'protein': {'g': proteinIntakeG, 'goalG': proteinGoalG},
    if (showsCarbs) 'carbs': {'g': carbsIntakeG, 'goalG': carbsGoalG},
    if (showsFat) 'fat': {'g': fatsIntakeG, 'goalG': fatsGoalG},
  };

  /// Reads the shape [toJson] wrote; older snapshots without a `macros`
  /// key read as null, so a reader falls back to the ring alone. A row that
  /// is absent is hidden; one of another shape makes the whole unreadable.
  static CalorieWidgetMacros? fromJson(Object? value) {
    if (value is! Map<String, Object?>) return null;
    final rows = [value['protein'], value['carbs'], value['fat']];
    if (rows.every((row) => row == null)) return null;
    if (rows.any((row) => row != null && row is! Map<String, Object?>)) {
      return null;
    }
    int figure(int row, String key) => switch (rows[row]) {
      final Map<String, Object?> figures => _nonNegative(figures[key]),
      _ => 0,
    };
    return CalorieWidgetMacros._some(
      showsProtein: rows[0] != null,
      showsCarbs: rows[1] != null,
      showsFat: rows[2] != null,
      proteinIntakeG: figure(0, 'g'),
      proteinGoalG: figure(0, 'goalG'),
      carbsIntakeG: figure(1, 'g'),
      carbsGoalG: figure(1, 'goalG'),
      fatsIntakeG: figure(2, 'g'),
      fatsGoalG: figure(2, 'goalG'),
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
      other.showsProtein == showsProtein &&
      other.showsCarbs == showsCarbs &&
      other.showsFat == showsFat;

  @override
  int get hashCode => Object.hash(
        proteinIntakeG,
        proteinGoalG,
        carbsIntakeG,
        carbsGoalG,
        fatsIntakeG,
        fatsGoalG,
        showsProtein,
        showsCarbs,
        showsFat,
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
  /// while the calories are hidden.
  final bool hasData;
  final String dayId;
  final int offsetMinutes;
  final int consumedKcal;
  final int goalKcal;

  /// The macros in [shown]. Null when there are none, when Home had no
  /// macro figures, and when calories are shown but have no goal.
  final CalorieWidgetMacros? macros;

  /// What the user wants to see (#1312). A figure that is hidden is not
  /// written, so none is left in the shared storage, and without calories
  /// the calorie widget shows its placeholder. Water and [nutrients] do not
  /// depend on it, see `shownNutrients`.
  final ShownNutrients shown;

  /// Null when Home had no water figures, or when the water goal is zero or
  /// less. Does not depend on [hasData].
  final CalorieWidgetWater? water;

  /// The panel nutrients the person has not hidden, for the nutrient
  /// widget. Does not depend on [hasData].
  final List<CalorieWidgetNutrient> nutrients;

  const CalorieWidgetSnapshot({
    required this.hasData,
    required this.dayId,
    required this.offsetMinutes,
    required this.consumedKcal,
    required this.goalKcal,
    this.macros,
    this.shown = const ShownNutrients(),
    this.water,
    this.nutrients = const [],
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
    ShownNutrients shown = const ShownNutrients(),
    CalorieWidgetWater? water,
    List<CalorieWidgetNutrient> nutrients = const [],
    DateTime? logicalDay,
    DateTime? now,
  }) {
    final offset = sanitiseOffsetMinutes(offsetMinutes);
    final day =
        logicalDay ??
        DayBoundaryCalc.logicalDayOfMinutes(now ?? DateTime.now(), offset);
    final goal = goalKcal.round();
    final hasData = goal > 0 && shown.energy;
    return CalorieWidgetSnapshot(
      hasData: hasData,
      dayId: formatDayId(day),
      offsetMinutes: offset,
      consumedKcal: hasData ? consumedKcal.round() : 0,
      goalKcal: hasData ? goal : 0,
      macros: hasData || !shown.energy ? macros?.only(shown) : null,
      shown: shown,
      water: water != null && water.goalMl > 0 ? water : null,
      nutrients: nutrients,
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
