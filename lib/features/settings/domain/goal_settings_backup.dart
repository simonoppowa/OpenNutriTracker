import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/domain/entity/nutrient_goal_keys.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';

/// The active profile's goal settings as they travel in a JSON backup, as
/// `goal_settings.json` (#1363).
///
/// Only the goals the config keeps per profile (see `ConfigDataSource`):
/// the kcal adjustment, the energy equation (#1311), the fixed daily kcal
/// goal (#671), the macro split, the gram macro goals (#642), the per-meal
/// kcal shares, the weekday calorie targets, the daily water goal and the
/// nutrient goals new days start with (#1316), plus the extra meals (#1562).
/// Device-wide preferences (theme, language, units, notifications, consents)
/// and the health-import state are left out; see `docs/export-format.md` for
/// why. The goals each past day was logged with stay on that day, in
/// `user_tracked_day.json`.
///
/// The weekly weight-goal pace and the calorie taper are stored on the
/// user, not in the config, but they change the kcal goal and onboarding
/// never asks for them, so they travel here too (#1395).
///
/// A null field means "no override, use the app's default", except for
/// [weeklyWeightGoal] and [caloriesTaperEnabled], where it means the backup
/// does not carry the setting and the device keeps its own. [extraMeals] is
/// an exception too: a restore only adds to that list, so a backup without
/// it takes no meal away.
class GoalSettingsBackup {
  /// Bumped only for a change an older reader would misread. A reader
  /// that meets a newer version skips the file rather than guess.
  static const formatVersion = 1;

  // The ranges the Settings dialogs enforce. Kept loose where an older
  // build's rounding could have stored a value just off the mark: the macro
  // split was truncated per macro before the largest-remainder fix, and
  // the meal shares are rounded per meal.
  static const minKcalAdjustment = -1000.0;
  static const maxKcalAdjustment = 1000.0;
  static const _macroSumTolerance = 0.05;
  static const _mealShareSumTolerance = 2;
  static const minDailyWaterGoalMl = 100;
  static const maxDailyWaterGoalMl = 10000;

  static const _weeklyWeightGoalKey = 'weeklyWeightGoalKg';
  static const _caloriesTaperKey = 'caloriesTaperEnabled';
  static const _targetsPausedKey = 'weekdayKcalTargetsPaused';
  static const _dateTargetsKey = 'dateKcalTargets';

  static const _mealKeys = [
    ConfigEntity.mealKeyBreakfast,
    ConfigEntity.mealKeyLunch,
    ConfigEntity.mealKeyDinner,
    ConfigEntity.mealKeySnack,
  ];

  final double? kcalAdjustment;

  /// The fixed daily kcal goal (#671), or null for the calculated goal.
  ///
  /// Added without a [formatVersion] bump: an older reader ignores the
  /// unknown key and restores the calculated goal with the offset, which
  /// is a fallback, not a misreading. A bump would make that reader skip
  /// every goal in the file.
  final double? fixedKcalGoal;

  /// The equation behind the calculated goal (#1311), or null for the
  /// default. Added without a [formatVersion] bump: an older reader ignores
  /// the key and calculates with IOM 2005, the only equation it has. A bump
  /// would make it skip every goal in the file.
  final EnergyEquationEntity? energyEquation;
  final double? carbGoalPct;
  final double? proteinGoalPct;
  final double? fatGoalPct;
  final Map<String, int>? mealKcalSharesPct;
  final int? dailyWaterGoalMl;
  final List<String> extraMeals;

  /// #642: whether the gram goals below are in effect. Null or false means
  /// the macro split applies. An older build ignores these four keys and
  /// restores the split, which is why they came without a version bump.
  final bool? macroGoalsInGrams;
  final double? carbGoalGrams;
  final double? proteinGoalGrams;
  final double? fatGoalGrams;

  /// Wrapped in a record because "no pace" is itself a setting to restore:
  /// a null `kgPerWeek` clears the pace, a null record leaves it alone.
  final ({double? kgPerWeek})? weeklyWeightGoal;
  final bool? caloriesTaperEnabled;

  /// Keyed by [NutrientGoalKeys]; null when never saved, empty when the
  /// user cleared them.
  final Map<String, double>? nutrientGoals;

  /// Keyed by ISO weekday, 1 = Monday (#749).
  final Map<int, int>? weekdayKcalTargets;

  /// Whether [weekdayKcalTargets] are paused. Added without a
  /// [formatVersion] bump: an older reader ignores the key and restores the
  /// targets as in effect, where a bump would make it skip every goal.
  final bool? weekdayKcalTargetsPaused;

  /// The exceptions to [weekdayKcalTargets] for single dates, keyed by
  /// `yyyy-MM-dd`; null means the normal goal. An older reader ignores them,
  /// and those dates then follow their weekday.
  final Map<String, int?>? dateKcalTargets;

  const GoalSettingsBackup({
    this.kcalAdjustment,
    this.fixedKcalGoal,
    this.energyEquation,
    this.carbGoalPct,
    this.proteinGoalPct,
    this.fatGoalPct,
    this.mealKcalSharesPct,
    this.dailyWaterGoalMl,
    this.macroGoalsInGrams,
    this.carbGoalGrams,
    this.proteinGoalGrams,
    this.fatGoalGrams,
    this.weeklyWeightGoal,
    this.caloriesTaperEnabled,
    this.nutrientGoals,
    this.weekdayKcalTargets,
    this.weekdayKcalTargetsPaused,
    this.dateKcalTargets,
    this.extraMeals = const [],
  });

  /// The goals stored in [config] and [user], with any value [fromJson]
  /// would reject written as null instead: exporting it would make the
  /// whole backup unrestorable. The app already ignores a corrupt value in
  /// [config] (see `ConfigEntity.fromConfigDBO`). It does not check the
  /// weekly pace, so a corrupt one still counts until it is restored.
  ///
  /// Without a [user] the backup carries no weekly pace and no taper.
  factory GoalSettingsBackup.fromConfigDBO(ConfigDBO config, {UserDBO? user}) {
    final macros = [
      config.userCarbGoalPct,
      config.userProteinGoalPct,
      config.userFatGoalPct,
    ];
    final macrosValid = _macroSplitError(macros) == null;
    final shares = config.mealKcalSharesPct;
    final water = config.dailyWaterGoalMl;
    final grams = [
      config.userCarbGoalGrams,
      config.userProteinGoalGrams,
      config.userFatGoalGrams,
    ];
    final gramsValid =
        grams.every((g) => g != null) && _macroGramsError(grams, false) == null;
    // Gram mode only with grams the app would use: all at 0 g, it uses the
    // split, and `fromJson` would reject the pair.
    final inGrams =
        MacroGramGoals.effective(
          inGrams: config.userMacroGoalsInGrams,
          carbs: grams[0],
          protein: grams[1],
          fat: grams[2],
        ) !=
        null;
    final pace = user?.weeklyWeightGoalKg;
    final nutrients = config.userNutrientGoals;
    final weekdayTargets = ConfigEntity.validWeekdayKcalTargets(
      config.weekdayKcalTargets,
    );
    return GoalSettingsBackup(
      kcalAdjustment: _kcalAdjustmentError(config.userKcalAdjustment) == null
          ? config.userKcalAdjustment
          : null,
      fixedKcalGoal: _fixedKcalGoalError(config.userFixedKcalGoal) == null
          ? config.userFixedKcalGoal
          : null,
      energyEquation: EnergyEquationEntity.fromKey(config.energyEquation),
      carbGoalPct: macrosValid ? macros[0] : null,
      proteinGoalPct: macrosValid ? macros[1] : null,
      fatGoalPct: macrosValid ? macros[2] : null,
      mealKcalSharesPct: shares != null && _mealSharesError(shares) == null
          ? {for (final k in _mealKeys) k: shares[k]!}
          : null,
      dailyWaterGoalMl: _waterGoalError(water) == null ? water : null,
      // Kept while the split is in use, so switching back after a restore
      // finds them, like on the device. Gram mode only travels with valid
      // grams; without them the app uses the split already.
      macroGoalsInGrams: inGrams ? true : null,
      carbGoalGrams: gramsValid ? grams[0] : null,
      proteinGoalGrams: gramsValid ? grams[1] : null,
      fatGoalGrams: gramsValid ? grams[2] : null,
      weeklyWeightGoal: user == null
          ? null
          : (kgPerWeek: _weeklyWeightGoalError(pace) == null ? pace : null),
      caloriesTaperEnabled: user?.caloriesTaperEnabled,
      nutrientGoals: nutrients == null
          ? null
          : NutrientGoalKeys.sanitise(nutrients),
      weekdayKcalTargets: weekdayTargets.isEmpty ? null : weekdayTargets,
      weekdayKcalTargetsPaused: config.weekdayKcalTargetsPaused,
      dateKcalTargets: ConfigEntity.validDateKcalTargets(
        config.dateKcalTargets,
      ),
      extraMeals: ExtraMealName.cleanAll(config.extraMeals ?? const []),
    );
  }

  /// Parses and validates a decoded `goal_settings.json`.
  ///
  /// Returns null when the file was written by a newer format this build
  /// does not know, so the rest of the backup still restores. Throws a
  /// [FormatException] when the file is not a valid goal-settings object.
  /// A missing key reads as null, which restores the app's default, except
  /// for the weekly pace and the taper: backups from before #1395 lack
  /// them, so there a missing key leaves the device's own value alone.
  /// Unknown keys are ignored.
  static GoalSettingsBackup? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) {
      throw const FormatException('goal settings must be a JSON object');
    }
    final version = json['version'];
    if (version is! int || version < 1) {
      throw FormatException('unsupported goal settings version: $version');
    }
    if (version > formatVersion) return null;

    final kcal = _optionalDouble(json, 'kcalAdjustment');
    final fixed = _optionalDouble(json, 'fixedKcalGoal');
    final equation = _optionalEquation(json, 'energyEquation');
    final macros = [
      _optionalDouble(json, 'carbGoalPct'),
      _optionalDouble(json, 'proteinGoalPct'),
      _optionalDouble(json, 'fatGoalPct'),
    ];
    final shares = _optionalShares(json, 'mealKcalSharesPct');
    final water = _optionalInt(json, 'dailyWaterGoalMl');
    final inGrams = _optionalBool(json, 'macroGoalsInGrams');
    final grams = [
      _optionalDouble(json, 'carbGoalGrams'),
      _optionalDouble(json, 'proteinGoalGrams'),
      _optionalDouble(json, 'fatGoalGrams'),
    ];
    final pace = _optionalDouble(json, _weeklyWeightGoalKey);
    final nutrients = _optionalNutrientGoals(json, 'nutrientGoals');
    final weekdayTargets = _optionalWeekdayTargets(json, 'weekdayKcalTargets');
    final extraMeals = _extraMeals(json, 'extraMeals');

    final error =
        _kcalAdjustmentError(kcal) ??
        _fixedKcalGoalError(fixed) ??
        _macroSplitError(macros) ??
        (shares == null ? null : _mealSharesError(shares)) ??
        _waterGoalError(water) ??
        _macroGramsError(grams, inGrams == true) ??
        _weeklyWeightGoalError(pace);
    if (error != null) throw FormatException(error);

    return GoalSettingsBackup(
      kcalAdjustment: kcal,
      fixedKcalGoal: fixed,
      energyEquation: equation,
      carbGoalPct: macros[0],
      proteinGoalPct: macros[1],
      fatGoalPct: macros[2],
      mealKcalSharesPct: shares == null
          ? null
          : {for (final k in _mealKeys) k: shares[k]!},
      dailyWaterGoalMl: water,
      macroGoalsInGrams: inGrams,
      carbGoalGrams: grams[0],
      proteinGoalGrams: grams[1],
      fatGoalGrams: grams[2],
      weeklyWeightGoal: json.containsKey(_weeklyWeightGoalKey)
          ? (kgPerWeek: pace)
          : null,
      caloriesTaperEnabled: json.containsKey(_caloriesTaperKey)
          ? _boolOrFalse(json, _caloriesTaperKey)
          : null,
      nutrientGoals: nutrients,
      weekdayKcalTargets: weekdayTargets,
      weekdayKcalTargetsPaused: _optionalBool(json, _targetsPausedKey),
      dateKcalTargets: _optionalDateTargets(json, _dateTargetsKey),
      extraMeals: extraMeals,
    );
  }

  Map<String, dynamic> toJson() => {
    'version': formatVersion,
    'kcalAdjustment': kcalAdjustment,
    'fixedKcalGoal': fixedKcalGoal,
    'energyEquation': energyEquation?.key,
    'carbGoalPct': carbGoalPct,
    'proteinGoalPct': proteinGoalPct,
    'fatGoalPct': fatGoalPct,
    'mealKcalSharesPct': mealKcalSharesPct,
    'dailyWaterGoalMl': dailyWaterGoalMl,
    'macroGoalsInGrams': macroGoalsInGrams,
    'carbGoalGrams': carbGoalGrams,
    'proteinGoalGrams': proteinGoalGrams,
    'fatGoalGrams': fatGoalGrams,
    if (weeklyWeightGoal case (:final kgPerWeek))
      _weeklyWeightGoalKey: kgPerWeek,
    _caloriesTaperKey: ?caloriesTaperEnabled,
    'nutrientGoals': nutrientGoals,
    'weekdayKcalTargets': weekdayKcalTargets?.map(
      (weekday, kcal) => MapEntry('$weekday', kcal),
    ),
    if (weekdayKcalTargetsPaused == true) _targetsPausedKey: true,
    if (dateKcalTargets?.isNotEmpty ?? false) _dateTargetsKey: dateKcalTargets,
    if (extraMeals.isNotEmpty) 'extraMeals': extraMeals,
  };

  static bool _boolOrFalse(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return false;
    if (value is! bool) {
      throw FormatException('$key must be true or false, got $value');
    }
    return value;
  }

  static double? _optionalDouble(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is! num || !value.isFinite) {
      throw FormatException('$key must be a number, got $value');
    }
    return value.toDouble();
  }

  static bool? _optionalBool(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is! bool) {
      throw FormatException('$key must be true or false, got $value');
    }
    return value;
  }

  static EnergyEquationEntity? _optionalEquation(
    Map<String, dynamic> json,
    String key,
  ) {
    final value = json[key];
    if (value == null) return null;
    final equation = value is String
        ? EnergyEquationEntity.fromKey(value)
        : null;
    if (equation == null) {
      throw FormatException('$key is not a known equation: $value');
    }
    return equation;
  }

  static int? _optionalInt(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is! int) {
      throw FormatException('$key must be a whole number, got $value');
    }
    return value;
  }

  static List<String> _extraMeals(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return const [];
    if (value is! List || value.any((name) => name is! String)) {
      throw FormatException('$key must be a list of meal names, got $value');
    }
    return ExtraMealName.cleanAll(value.cast<String>());
  }

  static Map<String, int>? _optionalShares(
    Map<String, dynamic> json,
    String key,
  ) {
    final value = json[key];
    if (value == null) return null;
    if (value is! Map<String, dynamic> || value.values.any((v) => v is! int)) {
      throw FormatException('$key must map meal names to whole numbers');
    }
    return value.cast<String, int>();
  }

  /// A map of nutrient to goal, each a finite amount of 0 or more. A
  /// nutrient this build does not know is skipped, as a newer build may
  /// add one.
  static Map<String, double>? _optionalNutrientGoals(
    Map<String, dynamic> json,
    String key,
  ) {
    final value = json[key];
    if (value == null) return null;
    if (value is! Map<String, dynamic>) {
      throw FormatException('$key must map nutrients to amounts');
    }
    final goals = <String, double>{};
    value.forEach((nutrient, amount) {
      if (!NutrientGoalKeys.all.contains(nutrient)) return;
      if (amount is! num || !amount.isFinite || amount < 0) {
        throw FormatException(
          '$key.$nutrient must be an amount of 0 or more, got $amount',
        );
      }
      goals[nutrient] = amount.toDouble();
    });
    return goals;
  }

  static Map<int, int>? _optionalWeekdayTargets(
    Map<String, dynamic> json,
    String key,
  ) {
    final value = json[key];
    if (value == null) return null;
    if (value is! Map<String, dynamic>) {
      throw FormatException('$key must map weekdays to whole numbers');
    }
    final targets = <int, int>{
      for (final MapEntry(key: weekday, value: kcal) in value.entries)
        if (int.tryParse(weekday) case final day? when kcal is int) day: kcal,
    };
    final valid = ConfigEntity.validWeekdayKcalTargets(targets);
    if (valid.length != value.length) {
      throw FormatException(
        '$key must map the weekdays 1 to 7 to whole numbers between '
        '${Ranges.minStoredWeekdayKcalTarget} and '
        '${Ranges.maxWeekdayKcalTarget}, got $value',
      );
    }
    return valid.isEmpty ? null : valid;
  }

  static Map<String, int?>? _optionalDateTargets(
    Map<String, dynamic> json,
    String key,
  ) {
    final value = json[key];
    if (value == null) return null;
    if (value is! Map<String, dynamic> ||
        value.values.any((kcal) => kcal is! int?)) {
      throw FormatException('$key must map dates to whole numbers or null');
    }
    final valid = ConfigEntity.validDateKcalTargets(value.cast<String, int?>());
    if (valid.length != value.length) {
      throw FormatException(
        '$key must map dates (yyyy-MM-dd) to null or whole numbers between '
        '${Ranges.minStoredWeekdayKcalTarget} and '
        '${Ranges.maxWeekdayKcalTarget}, got $value',
      );
    }
    return valid;
  }

  static String? _kcalAdjustmentError(double? kcal) {
    if (kcal == null) return null;
    // NaN fails every comparison, so it is checked for first: a stored NaN
    // would otherwise pass and make `jsonEncode` throw on export.
    if (!kcal.isFinite ||
        kcal < minKcalAdjustment ||
        kcal > maxKcalAdjustment) {
      return 'kcalAdjustment $kcal is outside '
          '$minKcalAdjustment..$maxKcalAdjustment';
    }
    return null;
  }

  static String? _fixedKcalGoalError(double? kcal) {
    if (kcal == null) return null;
    // NaN first, as for the adjustment.
    if (!kcal.isFinite ||
        kcal < Ranges.minFixedDailyKcalGoal ||
        kcal > Ranges.maxFixedDailyKcalGoal) {
      return 'fixedKcalGoal $kcal is outside '
          '${Ranges.minFixedDailyKcalGoal}..${Ranges.maxFixedDailyKcalGoal}';
    }
    return null;
  }

  /// The split is stored as three fractions that are set together, so it is
  /// all three or none.
  static String? _macroSplitError(List<double?> macros) {
    if (macros.every((m) => m == null)) return null;
    if (macros.any((m) => m == null)) {
      return 'the macro split needs carbs, protein and fat together';
    }
    if (macros.any((m) => !m!.isFinite || m < 0 || m > 1)) {
      return 'macro goals are fractions between 0 and 1, got $macros';
    }
    final sum = macros.fold<double>(0, (a, m) => a + m!);
    if ((sum - 1).abs() > _macroSumTolerance) {
      return 'the macro split adds up to $sum, not 1';
    }
    return null;
  }

  /// The gram goals are set together, so it is all three or none, each
  /// within what the Settings dialog accepts. [inGrams] needs them, and
  /// not all zero, or the app would silently use the split instead.
  static String? _macroGramsError(List<double?> grams, bool inGrams) {
    if (grams.every((g) => g == null)) {
      return inGrams ? 'macroGoalsInGrams needs the gram goals' : null;
    }
    if (grams.any((g) => g == null)) {
      return 'the gram goals need carbs, protein and fat together';
    }
    if (grams.any((g) => !MacroGramGoals.isValidGrams(g))) {
      return 'gram goals are between ${MacroGramGoals.minGrams} and '
          '${MacroGramGoals.maxGrams}, got $grams';
    }
    if (inGrams && grams.fold<double>(0, (a, g) => a + g!) <= 0) {
      return 'the gram goals are all zero';
    }
    return null;
  }

  static String? _mealSharesError(Map<String, int> shares) {
    if (!_mealKeys.every(shares.containsKey)) {
      return 'mealKcalSharesPct needs all of $_mealKeys';
    }
    final values = [for (final k in _mealKeys) shares[k]!];
    if (values.any((v) => v < 0 || v > 100)) {
      return 'meal shares are percentages between 0 and 100, got $values';
    }
    final sum = values.fold<int>(0, (a, v) => a + v);
    if ((sum - 100).abs() > _mealShareSumTolerance) {
      return 'the meal shares add up to $sum, not 100';
    }
    return null;
  }

  static String? _waterGoalError(int? water) {
    if (water == null) return null;
    if (water < minDailyWaterGoalMl || water > maxDailyWaterGoalMl) {
      return 'dailyWaterGoalMl $water is outside '
          '$minDailyWaterGoalMl..$maxDailyWaterGoalMl';
    }
    return null;
  }

  static String? _weeklyWeightGoalError(double? kgPerWeek) {
    if (kgPerWeek == null) return null;
    // NaN first, as for the kcal adjustment.
    if (!kgPerWeek.isFinite ||
        kgPerWeek < Ranges.minWeeklyWeightGoalKg ||
        kgPerWeek > Ranges.maxWeeklyWeightGoalKg) {
      return '$_weeklyWeightGoalKey $kgPerWeek is outside '
          '${Ranges.minWeeklyWeightGoalKg}..${Ranges.maxWeeklyWeightGoalKg}';
    }
    return null;
  }
}
