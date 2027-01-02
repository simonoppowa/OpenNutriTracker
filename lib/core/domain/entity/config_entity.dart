import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/domain/entity/nutrient_goal_keys.dart';
import 'package:opennutritracker/core/domain/entity/trends_chart.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/calc/active_energy_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';
import 'package:opennutritracker/core/utils/off_const.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';

class ConfigEntity extends Equatable {
  // #150: keys for the per-meal kcal share map. Kept as plain strings rather
  // than tied to IntakeTypeEntity so the persisted value stays stable across
  // any future enum renames.
  static const mealKeyBreakfast = 'breakfast';
  static const mealKeyLunch = 'lunch';
  static const mealKeyDinner = 'dinner';
  static const mealKeySnack = 'snack';

  /// Default share across breakfast / lunch / dinner / snack used when the
  /// user has never tuned the values themselves. Sums to 100; sensible
  /// without claiming to be medically prescriptive.
  static const Map<String, int> defaultMealKcalSharesPct = {
    mealKeyBreakfast: 30,
    mealKeyLunch: 40,
    mealKeyDinner: 20,
    mealKeySnack: 10,
  };

  final bool hasAcceptedDisclaimer;
  final bool hasAcceptedPolicy;
  final bool hasAcceptedSendAnonymousData;
  final AppThemeEntity appTheme;
  // Legacy single switch, kept as the fallback the three split preferences
  // derive from when the user has never touched them (see [fromConfigDBO]).
  final bool usesImperialUnits;
  // Three independent unit preferences. Food covers serving (g/oz) and volume
  // (ml/fl oz); height covers cm/ft; body weight is a three-way kg/lb/st.
  final bool usesImperialFoodUnits;
  final bool usesImperialHeightUnits;
  final BodyWeightUnit bodyWeightUnit;
  final double? userKcalAdjustment;
  // #671: see [ConfigDBO.userFixedKcalGoal]. Stored as read; the calc layer
  // ignores a value outside the allowed range.
  final double? userFixedKcalGoal;

  /// #1311: the equation behind the TDEE, and so behind the calorie goal.
  final EnergyEquationEntity energyEquation;
  final double? userCarbGoalPct;
  final double? userProteinGoalPct;
  final double? userFatGoalPct;
  // #642: absolute macro goals. See [macroGramGoals] for the ones in effect.
  final bool userMacroGoalsInGrams;
  final double? userCarbGoalGrams;
  final double? userProteinGoalGrams;
  final double? userFatGoalGrams;
  final bool showActivityTracking;
  final bool showMealMacros;
  final bool showBmiCard; // #1753
  final bool showEnergyAndMacros; // #1312
  final bool showMealKcalTargets; // #1642
  final bool notificationsEnabled;
  final int notificationHour;
  final int notificationMinute;

  /// #538: leave the daily reminder out on a day that already has food
  /// logged. False keeps it every day.
  final bool reminderSkipsLoggedDays;
  final String? selectedLocale;
  final bool showMicronutrients; // #237
  final EnergyUnit energyUnit; // #177, #1716
  final Map<String, int> mealKcalSharesPct; // #150
  /// The meals the user added next to the four usual ones (#1562), in the
  /// order they are listed. Empty, the default, means none.
  final List<String> extraMeals;
  final Map<String, int>? diarySortPreferences;
  // #160 follow-up: per-nutrient show/hide overrides for the daily panel.
  // Keys are nutrient identifiers (see `DailyNutrientPanel.nutrientKeys`),
  // values are explicit user overrides. A nutrient not present in this map
  // falls back to the default, which is currently "visible" for every
  // nutrient — see [isNutrientVisible].
  final Map<String, bool> nutrientPanelVisibility;

  /// #531: every chart on the Trends page once, in the order to show them.
  final List<TrendsChart> trendsChartOrder;
  final int dayStartOffsetHours; // #139: 0-23, default 0 (wall-clock midnight)
  final int
  dayStartOffsetMinutes; // #139 follow-up: 0-59, composes additively with hours
  // #32: nullable so "I haven't picked yet" can fall back to a
  // gendered default at read time. Once the user has touched the
  // setting, their override is persisted and survives a profile edit.
  final int? dailyWaterGoalMl;
  // #1316: the user's own per-nutrient goals, keyed by [NutrientGoalKeys].
  // Only valid amounts; a nutrient that is absent uses its default. Null
  // means never saved, an empty map that the user cleared them.
  final Map<String, double>? userNutrientGoals;

  /// Calorie targets of chosen weekdays in kcal, keyed by ISO weekday
  /// (1 = Monday), as stored (#749). A weekday without an entry uses the
  /// normal goal; empty means no schedule.
  final Map<int, int> weekdayKcalTargets;
  // #84: whether the user has acknowledged the one-time content warning
  // shown before the fasting timer becomes usable. Defaults to false; the
  // warning is shown until the user explicitly taps "I understand, enable
  // timer", which flips this to true.
  final bool fastingWarningAcknowledged;
  // #415: whether to harmonise the app palette with the user's system
  // wallpaper colours. Effective only on Android 12+ — every other
  // platform falls back to the static palette regardless of this value.
  final bool useMaterialYou;
  // #415 follow-up: custom accent colour packed as 32-bit ARGB. Overrides
  // Material You when set. Null means "use the platform default" — Material
  // You on Android 12+, the static palette elsewhere.
  final int? accentColor;
  // #165: explicit user override for the scanner's portrait lock. Null means
  // "follow the device" — the scanner falls back to locking portrait on
  // phone-sized screens and leaving rotation free on tablets. Once the user
  // taps the in-scanner toggle, their choice is stored here and sticks.
  final bool? scannerPortraitLock;
  // Per-source enable flags for the food search, keyed by backend
  // food_source code (see SPConst.foodSourceDisplayNames). A source not in
  // the map is enabled — see [isFoodSourceEnabled]. Open Food Facts has
  // its own entry under [OFFConst.offSourceCode] — see [isOffEnabled].
  final Map<String, bool> foodSourceToggles;

  /// True only when the active profile holds sample data seeded from the
  /// onboarding "try it with sample data" link, not a real user's own
  /// data — drives the Home screen's demo-mode banner. See
  /// `lib/core/utils/demo/demo_seeder.dart`.
  final bool isDemoData;

  /// Whether workouts are imported from Health Connect / Apple Health.
  /// Off until the user opts in, so no health data is read by default.
  final bool healthImportEnabled;

  /// Share of an imported workout's device-reported energy that counts
  /// toward the daily goal, as a fraction in [minHealthWorkoutKcalMultiplier]
  /// .. [maxHealthWorkoutKcalMultiplier]. Null means the user has not been
  /// given a suggestion yet — read it through
  /// [effectiveHealthWorkoutKcalMultiplier], never directly.
  final double? healthWorkoutKcalMultiplier;

  /// End of the window covered by the last successful import, or null if
  /// nothing has been imported yet (which backfills
  /// [healthImportBackfillDays] on the first run).
  final DateTime? healthLastImportAt;

  /// External record ids of imported workouts the user deleted, mapped to the
  /// workout's own start time. The importer skips them, so a deletion sticks
  /// instead of being undone by the next overlapping read. Empty when nothing
  /// has been deleted.
  ///
  /// The date is what bounds the list (#768): see
  /// [oldestUsefulTombstone] for the instant before which a tombstone can
  /// never match again.
  final Map<String, DateTime> healthDeletedWorkouts;

  /// Undated tombstones from before #768, which only a pre-release install can
  /// have. Kept separate rather than given an invented date, so that mapping a
  /// stored config into an entity stays a pure function of that config.
  ///
  /// They are folded into the dated map — and cleared — by the next write
  /// through `ConfigDataSource`. Until then they still have to be *visible*,
  /// which is what [healthDeletedExternalIds] is for: a read path that ignored
  /// them would re-import every workout the user had already deleted.
  final Set<String> legacyHealthDeletedExternalIds;

  /// Every id the importer must skip, dated or not. All its dedupe set needs.
  Set<String> get healthDeletedExternalIds => {
    ...healthDeletedWorkouts.keys,
    ...legacyHealthDeletedExternalIds,
  };

  /// Whether logged meals and water are mirrored into Health Connect / Apple
  /// Health, when the last run finished, and per diary day the fingerprint
  /// of what was last written (see `ExportDiaryToHealthUsecase`).
  final bool healthExportEnabled;
  final DateTime? healthLastExportAt;
  final Map<String, String> healthExportedDays;

  /// The earliest instant any future import could ask the platform about, and
  /// therefore the point before which a tombstone is dead weight rather than
  /// protection.
  ///
  /// Two windows have to be survivable, so this is the earlier of them:
  ///
  ///  * the window the *next* run will use — [healthLastImportAt] pushed back
  ///    by the importer's overlap tolerance;
  ///  * a full backfill, which is what a run with no watermark asks for.
  ///
  /// The watermark only ever moves forward, so the first of those advances and
  /// the list drains. The second is the floor: if a watermark were ever lost
  /// without the tombstones going with it, the next run would reach back
  /// [healthImportBackfillDays] and needs its tombstones intact. Taking the
  /// earlier of the two costs a few stale entries and cannot prune one that is
  /// still doing work.
  static DateTime oldestUsefulTombstone({
    required DateTime now,
    required DateTime? lastImportAt,
    required Duration overlapTolerance,
  }) {
    final backfillFloor = now
        .subtract(const Duration(days: healthImportBackfillDays))
        .subtract(overlapTolerance);
    if (lastImportAt == null) return backfillFloor;
    final nextWindowStart = lastImportAt.subtract(overlapTolerance);
    return nextWindowStart.isBefore(backfillFloor)
        ? nextWindowStart
        : backfillFloor;
  }

  /// #1126: default the meal-detail unit dropdown to weight/volume even
  /// when the food has a scalable serving. False = keep the pre-existing
  /// behaviour (prefer serving whenever one exists) — flipped only from
  /// Settings → Meal Detail.
  final bool defaultToRawFoodUnits;

  /// #1250: whether this profile shares its recent foods with the device's
  /// other profiles that have this on too, and sees theirs under Recent.
  final bool shareRecentFoods;
  /// #1758: less spacing on Home and in the Diary. Device-wide, off unless
  /// switched on.
  final bool compactLayout;
  /// #1304: whether the active profile's custom trackers are shown. Off until
  /// the user switches them on; off again keeps what was logged.
  final bool customTrackersEnabled;

  /// #1756: whether the calorie goal goes by Apple Health's active energy.
  /// Ask [activeEnergyFor] whether it does on a given day.
  final bool activeEnergyGoalEnabled;

  /// The last active energy read, of whichever day that was.
  final ActiveEnergyOfDay? activeEnergyOfDay;

  /// Which revision of the privacy policy the user has been shown a *notice*
  /// about. Zero for every install that predates the field, which is exactly
  /// who the notice is for.
  ///
  /// Not a record of what anyone agreed to. #874 settled that the onboarding
  /// checkbox is an acknowledgement and no legal basis rests on it, so there
  /// is nothing here to re-collect — this only answers "have they been told".
  final int policyNoticeRevisionSeen;

  /// Bounds on the calorie-credit multiplier. The floor sits at 50% because
  /// even the most compensating decile in Careau et al. 2021 keeps roughly
  /// half of the exercise deficit; the ceiling is "credit every calorie",
  /// which is what the app did before the setting existed.
  static const double minHealthWorkoutKcalMultiplier = 0.5;
  static const double maxHealthWorkoutKcalMultiplier = 1.0;

  /// How far back an import reaches when there is no watermark, or when the
  /// user asked for it.
  static const int healthImportBackfillDays = 30;

  /// How far back the export looks for days that have never been written.
  static const int healthExportBackfillDays = 30;

  /// Default daily water goal in millilitres for the home chip when the
  /// user has not picked one yet.
  ///
  /// The popular "8 × 8 oz = 2 L of plain water" target has no
  /// scientific basis — Valtin (2002, AJP-Reg) traced it to a misreading
  /// of a 1945 US Food and Nutrition Board note that explicitly said
  /// "most of this quantity is contained in prepared foods". No major
  /// guideline body recommends a single "2 L of plain water" figure
  /// today.
  ///
  /// Picking 1500 ml lands inside the NHS Eatwell Guide's "6 to 8 cups
  /// or glasses of fluid a day" (≈ 1.2–1.5 L of drinks of any kind)
  /// and is consistent with the EFSA 2010 Adequate Intake of 2.0 L/day
  /// total water for women / 2.5 L/day for men once the ~20% EFSA
  /// attributes to food moisture is subtracted. The user can adjust it
  /// from 100 to 10000 ml in Settings → Calculations whenever a
  /// different target fits their own activity level, climate, or
  /// clinical advice.
  ///
  /// Sources:
  ///   * NHS, "Water, drinks and your health" —
  ///     https://www.nhs.uk/live-well/eat-well/food-guidelines-and-food-labels/water-drinks-nutrition/
  ///   * EFSA NDA Panel, "Scientific Opinion on Dietary Reference
  ///     Values for water", EFSA Journal 2010;8(3):1459.
  ///   * Valtin H., "Drink at least eight glasses of water a day.
  ///     Really?", AJP-Reg 2002;283(5):R993–R1004.
  static const int defaultDailyWaterGoalMl = 1500;

  /// Gendered seed defaults applied when [dailyWaterGoalMl] is null —
  /// derived from EFSA 2010 total-water AI (2.0 L women / 2.5 L men)
  /// minus the ~20% food-moisture share. Non-binary users fall back to
  /// the female / male / averaged figure based on their
  /// [CaloriesProfileEntity], which is the same decoupling the TDEE
  /// calculator uses so a user only states their reference body
  /// chemistry once.
  static const int waterGoalFemaleMl = 1500;
  static const int waterGoalMaleMl = 1900;
  static const int waterGoalAveragedMl = 1700;

  const ConfigEntity(
    this.hasAcceptedDisclaimer,
    this.hasAcceptedPolicy,
    this.hasAcceptedSendAnonymousData,
    this.appTheme, {
    this.usesImperialUnits = false,
    this.usesImperialFoodUnits = false,
    this.usesImperialHeightUnits = false,
    this.bodyWeightUnit = BodyWeightUnit.kg,
    this.userKcalAdjustment,
    this.userFixedKcalGoal,
    this.energyEquation = EnergyEquationEntity.defaultEquation,
    this.userCarbGoalPct,
    this.userProteinGoalPct,
    this.userFatGoalPct,
    this.userMacroGoalsInGrams = false,
    this.userCarbGoalGrams,
    this.userProteinGoalGrams,
    this.userFatGoalGrams,
    this.showActivityTracking = true,
    this.showMealMacros = true,
    this.showBmiCard = true,
    this.showEnergyAndMacros = true,
    this.showMealKcalTargets = true,
    this.notificationsEnabled = false,
    this.notificationHour = 8,
    this.notificationMinute = 0,
    this.reminderSkipsLoggedDays = false,
    this.selectedLocale,
    this.showMicronutrients = false,
    this.energyUnit = EnergyUnit.kcal,
    this.mealKcalSharesPct = defaultMealKcalSharesPct,
    this.diarySortPreferences,
    this.nutrientPanelVisibility = const <String, bool>{},
    this.trendsChartOrder = TrendsChart.values,
    this.dayStartOffsetHours = 0,
    this.dayStartOffsetMinutes = 0,
    this.dailyWaterGoalMl,
    this.userNutrientGoals,
    this.weekdayKcalTargets = const <int, int>{},
    this.fastingWarningAcknowledged = false,
    this.useMaterialYou = true,
    this.accentColor,
    this.scannerPortraitLock,
    this.foodSourceToggles = const <String, bool>{},
    this.isDemoData = false,
    this.healthImportEnabled = false,
    this.healthWorkoutKcalMultiplier,
    this.healthLastImportAt,
    this.healthDeletedWorkouts = const <String, DateTime>{},
    this.legacyHealthDeletedExternalIds = const <String>{},
    this.healthExportEnabled = false,
    this.healthLastExportAt,
    this.healthExportedDays = const <String, String>{},
    this.policyNoticeRevisionSeen = 0,
    this.defaultToRawFoodUnits = false,
    this.extraMeals = const <String>[],
    this.shareRecentFoods = false,
    this.compactLayout = false,
    this.customTrackersEnabled = false,
    this.activeEnergyGoalEnabled = false,
    this.activeEnergyOfDay,
  });

  /// The multiplier the importer actually applies. Falls back to crediting
  /// every device-reported calorie, which is what a user who has never seen
  /// the setting would expect from the rest of the app.
  double get effectiveHealthWorkoutKcalMultiplier =>
      healthWorkoutKcalMultiplier ?? maxHealthWorkoutKcalMultiplier;

  /// Resolves the daily water goal for the home chip. Returns the user's
  /// stored override if one exists, otherwise the gendered seed default
  /// derived from EFSA 2010 (see [defaultDailyWaterGoalMl] for the full
  /// reasoning and citations). Non-binary users fall back to the same
  /// `CaloriesProfileEntity` they pick for TDEE — averaged sits at the
  /// midpoint of the female / male figures.
  int effectiveDailyWaterGoalMl(
    UserGenderEntity gender, {
    CaloriesProfileEntity? caloriesProfile,
  }) {
    final stored = dailyWaterGoalMl;
    if (stored != null) return stored;
    return seedWaterGoalForGender(gender, caloriesProfile: caloriesProfile);
  }

  /// Gendered seed used when no override is stored. Public so the goal
  /// dialog can show "reset to the gender-appropriate default" without
  /// having to recompute the rules itself.
  static int seedWaterGoalForGender(
    UserGenderEntity gender, {
    CaloriesProfileEntity? caloriesProfile,
  }) {
    switch (gender) {
      case UserGenderEntity.male:
        return waterGoalMaleMl;
      case UserGenderEntity.female:
        return waterGoalFemaleMl;
      case UserGenderEntity.nonBinary:
        switch (caloriesProfile ?? CaloriesProfileEntity.averaged) {
          case CaloriesProfileEntity.testosteroneTypical:
            return waterGoalMaleMl;
          case CaloriesProfileEntity.estrogenTypical:
            return waterGoalFemaleMl;
          case CaloriesProfileEntity.averaged:
            return waterGoalAveragedMl;
        }
    }
  }

  /// Whether a particular nutrient on the daily panel should be rendered.
  /// All nutrients default to visible; the user can hide individual ones
  /// from Settings → Nutrients.
  bool isNutrientVisible(String key) => nutrientPanelVisibility[key] ?? true;

  /// Whether a backend food source should contribute to search results.
  /// Sources default to enabled; the user can disable individual ones from
  /// Settings → Food databases. Open Food Facts is not covered by this map
  /// and is always enabled.
  bool isFoodSourceEnabled(String sourceCode) =>
      foodSourceToggles[sourceCode] ?? true;

  /// Whether product search and barcode scans may use Open Food Facts.
  /// On unless the user switched it off in Settings → Food databases, so
  /// every install from before #946 keeps searching it.
  bool get isOffEnabled => isFoodSourceEnabled(OFFConst.offSourceCode);

  /// The combined day-start offset in minutes — what callers actually need
  /// when comparing two `DateTime`s under the configured boundary. Hours and
  /// minutes compose additively, so 4 h + 30 m and 0 h + 270 m both resolve
  /// to the same 270-minute shift.
  int get dayStartOffsetTotalMinutes =>
      dayStartOffsetHours * 60 + dayStartOffsetMinutes;

  factory ConfigEntity.fromConfigDBO(ConfigDBO dbo) => ConfigEntity(
    dbo.hasAcceptedDisclaimer,
    dbo.hasAcceptedPolicy,
    dbo.hasAcceptedSendAnonymousData,
    AppThemeEntity.fromAppThemeDBO(dbo.selectedAppTheme),
    usesImperialUnits: dbo.usesImperialUnits ?? false,
    usesImperialFoodUnits:
        dbo.usesImperialFoodUnits ?? (dbo.usesImperialUnits ?? false),
    usesImperialHeightUnits:
        dbo.usesImperialHeightUnits ?? (dbo.usesImperialUnits ?? false),
    bodyWeightUnit: dbo.bodyWeightUnitIndex != null
        ? BodyWeightUnit.fromIndex(dbo.bodyWeightUnitIndex!)
        : ((dbo.usesImperialUnits ?? false)
              ? BodyWeightUnit.lb
              : BodyWeightUnit.kg),
    userKcalAdjustment: dbo.userKcalAdjustment,
    userFixedKcalGoal: dbo.userFixedKcalGoal,
    energyEquation:
        EnergyEquationEntity.fromKey(dbo.energyEquation) ??
        EnergyEquationEntity.defaultEquation,
    userCarbGoalPct: dbo.userCarbGoalPct,
    userProteinGoalPct: dbo.userProteinGoalPct,
    userFatGoalPct: dbo.userFatGoalPct,
    userMacroGoalsInGrams: dbo.userMacroGoalsInGrams ?? false,
    userCarbGoalGrams: dbo.userCarbGoalGrams,
    userProteinGoalGrams: dbo.userProteinGoalGrams,
    userFatGoalGrams: dbo.userFatGoalGrams,
    showActivityTracking: dbo.showActivityTracking ?? true,
    showMealMacros: dbo.showMealMacros ?? true,
    showBmiCard: dbo.showBmiCard ?? true,
    showEnergyAndMacros: dbo.showEnergyAndMacros ?? true,
    showMealKcalTargets: dbo.showMealKcalTargets ?? true,
    notificationsEnabled: dbo.notificationsEnabled ?? false,
    notificationHour: dbo.notificationHour ?? 8,
    notificationMinute: dbo.notificationMinute ?? 0,
    reminderSkipsLoggedDays: dbo.reminderSkipsLoggedDays ?? false,
    selectedLocale: dbo.selectedLocale,
    showMicronutrients: dbo.showMicronutrients ?? false,
    energyUnit: EnergyUnit.fromStored(
      dbo.energyUnitIndex,
      usesKilojoules: dbo.usesKilojoules,
    ),
    mealKcalSharesPct:
        _sanitiseShares(dbo.mealKcalSharesPct) ?? defaultMealKcalSharesPct,
    diarySortPreferences: dbo.diarySortPreferences,
    nutrientPanelVisibility:
        dbo.nutrientPanelVisibility ?? const <String, bool>{},
    trendsChartOrder: TrendsChart.resolveOrder(dbo.trendsChartOrder),
    dayStartOffsetHours: _normaliseOffsetHours(dbo.dayStartOffsetHours),
    dayStartOffsetMinutes: _normaliseOffsetMinutes(dbo.dayStartOffsetMinutes),
    dailyWaterGoalMl: _normaliseWaterGoal(dbo.dailyWaterGoalMl),
    userNutrientGoals: dbo.userNutrientGoals == null
        ? null
        : NutrientGoalKeys.sanitise(dbo.userNutrientGoals),
    weekdayKcalTargets: validWeekdayKcalTargets(dbo.weekdayKcalTargets),
    fastingWarningAcknowledged: dbo.fastingWarningAcknowledged ?? false,
    useMaterialYou: dbo.useMaterialYou ?? true,
    accentColor: _normaliseAccentColor(dbo.accentColor),
    scannerPortraitLock: dbo.scannerPortraitLock,
    foodSourceToggles: dbo.foodSourceToggles != null
        ? Map<String, bool>.from(dbo.foodSourceToggles!)
        : const <String, bool>{},
    isDemoData: dbo.isDemoData ?? false,
    healthImportEnabled: dbo.healthImportEnabled ?? false,
    healthWorkoutKcalMultiplier: _normaliseHealthMultiplier(
      dbo.healthWorkoutKcalMultiplier,
    ),
    healthLastImportAt: dbo.healthLastImportAt,
    policyNoticeRevisionSeen: dbo.policyNoticeRevisionSeen ?? 0,
    healthDeletedWorkouts: dbo.healthDeletedWorkouts != null
        ? Map<String, DateTime>.from(dbo.healthDeletedWorkouts!)
        : const <String, DateTime>{},
    legacyHealthDeletedExternalIds: dbo.healthDeletedExternalIds != null
        ? Set<String>.from(dbo.healthDeletedExternalIds!)
        : const <String>{},
    healthExportEnabled: dbo.healthExportEnabled ?? false,
    healthLastExportAt: dbo.healthLastExportAt,
    healthExportedDays: dbo.healthExportedDays != null
        ? Map<String, String>.from(dbo.healthExportedDays!)
        : const <String, String>{},
    defaultToRawFoodUnits: dbo.defaultToRawFoodUnits ?? false,
    extraMeals: ExtraMealName.cleanAll(dbo.extraMeals ?? const []),
    shareRecentFoods: dbo.shareRecentFoods ?? false,
    compactLayout: dbo.compactLayout ?? false,
    customTrackersEnabled: dbo.customTrackersEnabled ?? false,
    activeEnergyGoalEnabled: dbo.activeEnergyGoalEnabled ?? false,
    activeEnergyOfDay: ActiveEnergyOfDay.fromStored(dbo.activeEnergyOfDay),
  );

  /// The gram macro goals in effect (#642), or null when the percentage
  /// split applies: gram mode is off, or a stored value is invalid.
  MacroGrams? get macroGramGoals => MacroGramGoals.effective(
    inGrams: userMacroGoalsInGrams,
    carbs: userCarbGoalGrams,
    protein: userProteinGoalGrams,
    fat: userFatGoalGrams,
  );

  /// What Apple Health says about [day] when active energy decides its
  /// calorie goal in place of the activity level (#1756), else null.
  ///
  /// The one place that says when it does: the switch is on, [day] is the
  /// current logical day, and no goal the user set themselves applies to it.
  /// The goal, its breakdown and the marker on the day's row all ask here.
  /// [day] is a day label; only its date counts.
  ///
  /// A day nothing was read for yet counts as one without data.
  ActiveEnergyReading? activeEnergyFor(DateTime day) {
    if (!activeEnergyGoalEnabled ||
        weekdayKcalTargets[day.weekday] != null ||
        CalorieGoalCalc.validFixedKcalGoal(userFixedKcalGoal) != null) {
      return null;
    }
    final dayKey = day.toParsedDay();
    final today = DayBoundaryCalc.currentLogicalDayMinutes(
      dayStartOffsetTotalMinutes,
    );
    if (dayKey != today.toParsedDay()) return null;
    final last = activeEnergyOfDay;
    return last != null &&
            last.day == dayKey &&
            last.dayStartMinutes == dayStartOffsetTotalMinutes
        ? last.reading
        : const ActiveEnergyReading.missing(ActiveEnergyFallback.noData);
  }

  /// Whether the calorie goal of [day] is made from active energy: it is to
  /// decide it, and there is a value to do so with.
  bool isGoalFromActiveEnergyOn(DateTime day) {
    final reading = activeEnergyFor(day);
    return reading != null && ActiveEnergyGoalCalc.isUsable(reading);
  }

  /// Returns the recommended kcal target for [mealKey] given a daily goal.
  /// 0 means the meal has no target to show: its share is 0 %, or the user
  /// turned the per-meal targets off (#1642). The shares themselves are
  /// kept, so turning the targets back on restores them.
  double targetKcalForMeal(String mealKey, double dailyKcalGoal) {
    if (!showMealKcalTargets) return 0;
    final pct = mealKcalSharesPct[mealKey] ?? 0;
    return (dailyKcalGoal * pct) / 100;
  }

  /// Drops any keys outside the known set and only returns a map if all four
  /// expected meals are present. Defensive in case the stored map was written
  /// by an older or partially-broken build.
  static Map<String, int>? _sanitiseShares(Map<String, int>? raw) {
    if (raw == null) return null;
    final keys = [mealKeyBreakfast, mealKeyLunch, mealKeyDinner, mealKeySnack];
    if (!keys.every(raw.containsKey)) return null;
    return {for (final k in keys) k: raw[k] ?? 0};
  }

  /// The entries of [raw] that name a weekday and hold a usable target. The
  /// rest is damaged and dropped, so those days use the normal goal (#749).
  static Map<int, int> validWeekdayKcalTargets(Map<int, int>? raw) => {
    for (final MapEntry(key: weekday, value: kcal) in (raw ?? const {}).entries)
      if (weekday >= DateTime.monday &&
          weekday <= DateTime.sunday &&
          kcal >= Ranges.minStoredWeekdayKcalTarget &&
          kcal <= Ranges.maxWeekdayKcalTarget)
        weekday: kcal,
  };

  static int _normaliseOffsetHours(int? raw) {
    if (raw == null) return 0;
    if (raw < 0 || raw > 23) return 0;
    return raw;
  }

  // Defensive clamp so a corrupt or hand-edited Hive value can't push the
  // total offset past the next wall-clock day. 0-59 is the supported range.
  static int _normaliseOffsetMinutes(int? raw) {
    if (raw == null) return 0;
    if (raw < 0) return 0;
    if (raw > 59) return 59;
    return raw;
  }

  // Defensive clamp on the persisted water goal. null means "no
  // override stored" — caller falls back to the gendered seed in
  // [seedWaterGoalForGender]. A non-null value outside 100–10000 ml is
  // treated as corrupt and dropped to null so the seed kicks in.
  static int? _normaliseWaterGoal(int? raw) {
    if (raw == null) return null;
    if (raw < 100 || raw > 10000) return null;
    return raw;
  }

  // Defensive clamp on the persisted calorie-credit multiplier. Null means
  // "no suggestion stored" — [effectiveHealthWorkoutKcalMultiplier] then
  // credits the full device figure. A stored value outside the supported
  // range is treated as corrupt and dropped to null rather than silently
  // scaling every future import by a nonsense factor.
  static double? _normaliseHealthMultiplier(double? raw) {
    if (raw == null) return null;
    if (raw < minHealthWorkoutKcalMultiplier ||
        raw > maxHealthWorkoutKcalMultiplier) {
      return null;
    }
    return raw;
  }

  // Defensive clamp on the persisted accent colour. Null means "no custom
  // colour stored" — the platform default kicks in. Anything else is
  // accepted as a 32-bit ARGB int (negative values come from packing the
  // top byte's alpha=0xFF, so don't try to reject them on range).
  static int? _normaliseAccentColor(int? raw) {
    return raw;
  }

  @override
  List<Object?> get props => [
    hasAcceptedDisclaimer,
    hasAcceptedPolicy,
    hasAcceptedSendAnonymousData,
    usesImperialUnits,
    usesImperialFoodUnits,
    usesImperialHeightUnits,
    bodyWeightUnit,
    userKcalAdjustment,
    userFixedKcalGoal,
    energyEquation,
    userCarbGoalPct,
    userProteinGoalPct,
    userFatGoalPct,
    userMacroGoalsInGrams,
    userCarbGoalGrams,
    userProteinGoalGrams,
    userFatGoalGrams,
    showActivityTracking,
    showMealMacros,
    showBmiCard,
    showEnergyAndMacros,
    showMealKcalTargets,
    notificationsEnabled,
    notificationHour,
    notificationMinute,
    reminderSkipsLoggedDays,
    selectedLocale,
    showMicronutrients,
    energyUnit,
    mealKcalSharesPct,
    diarySortPreferences,
    nutrientPanelVisibility,
    trendsChartOrder,
    dayStartOffsetHours,
    dayStartOffsetMinutes,
    dailyWaterGoalMl,
    userNutrientGoals,
    weekdayKcalTargets,
    fastingWarningAcknowledged,
    useMaterialYou,
    accentColor,
    scannerPortraitLock,
    foodSourceToggles,
    isDemoData,
    healthImportEnabled,
    healthWorkoutKcalMultiplier,
    healthLastImportAt,
    healthDeletedWorkouts,
    legacyHealthDeletedExternalIds,
    healthExportEnabled,
    healthLastExportAt,
    healthExportedDays,
    policyNoticeRevisionSeen,
    defaultToRawFoodUnits,
    extraMeals,
    shareRecentFoods,
    compactLayout,
    customTrackersEnabled,
    activeEnergyGoalEnabled,
    activeEnergyOfDay,
  ];
}
