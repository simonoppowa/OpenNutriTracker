import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:opennutritracker/core/data/dbo/app_theme_dbo.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';

part 'config_dbo.g.dart';

@HiveType(typeId: 13)
@JsonSerializable() // Used for exporting to JSON
class ConfigDBO extends HiveObject {
  @HiveField(0)
  bool hasAcceptedDisclaimer;
  @HiveField(1)
  bool hasAcceptedPolicy;
  @HiveField(2)
  bool hasAcceptedSendAnonymousData;
  @HiveField(3)
  AppThemeDBO selectedAppTheme;
  @HiveField(4)
  bool? usesImperialUnits;
  @HiveField(5)
  double? userKcalAdjustment;
  @HiveField(6)
  double? userCarbGoalPct;
  @HiveField(7)
  double? userProteinGoalPct;
  @HiveField(8)
  double? userFatGoalPct;
  @HiveField(9)
  bool? showActivityTracking;
  @HiveField(10)
  bool? notificationsEnabled;
  @HiveField(11)
  int? notificationHour;
  @HiveField(12)
  int? notificationMinute;
  @HiveField(13)
  String? selectedLocale;
  @HiveField(14)
  bool? showMealMacros;
  @HiveField(15)
  bool? showMicronutrients; // #237: null means default (false)
  @HiveField(16)
  bool? usesKilojoules; // #177: null means default (false → kcal)
  // #150: per-meal kcal share, percent values keyed by meal type
  // ("breakfast" / "lunch" / "dinner" / "snack"). Null means use defaults.
  @HiveField(17)
  Map<String, int>? mealKcalSharesPct;
  @HiveField(18)
  String? customMealFormMode; // #232: 'simple' or 'advanced'; null means default (simple)
  @HiveField(19)
  int? dayStartOffsetHours; // #139: 0-23, null means default (0 = wall-clock midnight)
  // #160 follow-up: per-nutrient show/hide map for the daily nutrient panel.
  // Keys are nutrient identifiers from [DailyNutrientPanel]; values are
  // explicit user overrides. A nutrient not present in the map (or a null
  // map altogether) means "use the default visibility", which is currently
  // visible for every nutrient — see [ConfigEntity.isNutrientVisible].
  @HiveField(22)
  Map<String, bool>? nutrientPanelVisibility;

  /// Per-meal sort preference for the diary day view. Keys are meal type
  /// strings (`breakfast` / `lunch` / `dinner` / `snack`) and values are the
  /// `DiarySortType` enum index. Nullable so existing configs without a
  /// persisted preference keep falling back to the widget-state default
  /// (`DiarySortType.timeAdded`) until the user picks a sort.
  @HiveField(21)
  Map<String, int>? diarySortPreferences;
  // #139 follow-up: 0-59 minute companion. Composes additively with
  // dayStartOffsetHours so existing users with hours=4 and a null minutes
  // value see a 4:00 boundary, unchanged.
  @HiveField(23)
  int? dayStartOffsetMinutes;
  // #32: configurable daily water goal in millilitres. Null means use the
  // default (2000 ml), so existing configs without a stored value keep
  // working without a migration.
  @HiveField(24)
  int? dailyWaterGoalMl;
  // #84: persisted acknowledgement of the disordered-eating sensitivity
  // warning shown the first time the fasting screen is opened. Once true,
  // the warning dialog stays suppressed. Nullable so existing configs
  // (and never-opened users) keep being treated as "not yet acknowledged".
  @HiveField(25)
  bool? fastingWarningAcknowledged;
  // #415: opt-in Material You dynamic colour scheme. Null means the user
  // has not made a deliberate choice yet, which the UI treats as "on" — the
  // wallpaper-derived palette only actually appears on Android 12+, and on
  // every other platform the static palette is what shows up regardless.
  @HiveField(20)
  bool? useMaterialYou;
  // #415 follow-up: custom accent colour packed as a 32-bit ARGB value
  // (e.g. 0xFFFF5733). Stores the full colour rather than just a hue so
  // hex entry can round-trip without losing saturation or lightness.
  // Null means "use the platform default" — Material You on Android 12+,
  // the static palette elsewhere.
  @HiveField(26)
  int? accentColor;
  // #165: whether the barcode scanner forces portrait. Null means the user
  // has not made a deliberate choice, which the scanner treats as "follow the
  // device" — locked on phone-sized screens (so the camera preview can't tip
  // sideways) and free on tablets (so a landscape tablet isn't forced upright).
  @HiveField(27)
  bool? scannerPortraitLock;
  // Three independent unit preferences that together replace the original
  // single `usesImperialUnits` switch. Each is nullable so existing installs
  // fall back to the legacy flag (see `ConfigEntity.fromConfigDBO`) and keep
  // their current behaviour without a migration. `usesImperialUnits` is kept
  // around as that fallback and as a coherent value for an older build.
  @HiveField(28)
  bool? usesImperialFoodUnits; // g/oz + ml/fl oz
  @HiveField(29)
  bool? usesImperialHeightUnits; // cm/ft
  // Body weight is a three-way choice (kg / lb / st), persisted as the
  // BodyWeightUnit enum index. Null means "derive from usesImperialUnits".
  @HiveField(30)
  int? bodyWeightUnitIndex;
  // Food-source selection for the search screens. Keys are backend
  // food_source codes (see SPConst.foodSourceDisplayNames); a source absent
  // from the map — or a null map altogether — is enabled, so newly added
  // sources default to on and existing installs need no migration. Open
  // Food Facts is always enabled and deliberately has no entry here.
  @HiveField(31)
  Map<String, bool>? foodSourceToggles;
  // Set true only by the demo-data seeder (see
  // `lib/core/utils/demo/demo_seeder.dart`) when the active profile holds
  // sample data seeded from the onboarding "try it with sample data" link,
  // rather than a real user's own data. Null/false means real data — the
  // Home screen's demo-mode banner only ever appears when this is true.
  // `DeleteAllUserDataUsecase.deleteAll()` clears the whole config box, so
  // leaving demo mode clears this for free.
  @HiveField(32)
  bool? isDemoData;
  // Opt-in workout import from Health Connect (Android) / Apple Health (iOS).
  // Null means the user has never enabled it, which reads as off — no health
  // data is touched until they say so.
  @HiveField(33)
  bool? healthImportEnabled;
  // Share of an imported workout's device-reported energy that counts toward
  // the daily goal, stored as a fraction in 0.50–1.00. Null means "not chosen
  // yet"; the settings flow writes a body-composition-derived suggestion the
  // moment import is switched on (see WorkoutCompensationCalc).
  @HiveField(34)
  double? healthWorkoutKcalMultiplier;
  // Watermark: the end of the window the last successful import read. Doubles
  // as the debounce timestamp so a resume storm can't hammer the platform.
  @HiveField(35)
  DateTime? healthLastImportAt;
  // External record ids of imported workouts the user has deleted. The
  // importer's dedupe set is built from the activities actually on file, so
  // without this the next overlapping read would file a deleted workout all
  // over again. Kept indefinitely — it only grows by one entry per deletion,
  // and forgetting an entry resurrects the workout it stands for. Null means
  // nothing has been deleted.
  // Superseded by [healthDeletedWorkouts], which carries the date each
  // tombstone needs in order to be prunable. Read once and folded into the
  // new field, then cleared — see `ConfigDataSource._migrateDeletedWorkouts`.
  // Only pre-release installs can have anything here; #651 has not shipped.
  @HiveField(36)
  List<String>? healthDeletedExternalIds;
  // External record ids of imported workouts the user deleted, mapped to the
  // workout's own start time. The importer skips them, so a deletion sticks
  // instead of being undone by the next overlapping read.
  //
  // The date is what makes this boundable (#768). A tombstone is only ever
  // consulted against workouts the platform returns for the import window, so
  // once its workout falls outside the widest window any future run could ask
  // for, it can never match again and is dropped. Without a date the list grew
  // with the lifetime of the install rather than with recent activity.
  @HiveField(38)
  Map<String, DateTime>? healthDeletedWorkouts;
  // Which revision of the privacy policy the user has been *shown a notice
  // about* — not which one they accepted, which `hasAcceptedPolicy` cannot
  // answer because it is an unversioned bool (#887).
  //
  // Device-wide rather than per-profile: the policy describes what the app
  // does, not what one profile does, so it is deliberately absent from the
  // personal-field overlay in `ConfigDataSource._readMerged` and therefore
  // read from the shared app box. A second profile does not get the notice
  // again.
  //
  // Null means "no notice has ever been shown", which is every install that
  // existed before the field did — exactly the users the notice is for.
  @HiveField(37)
  int? policyNoticeRevisionSeen;
  // #1126: default the meal-detail unit dropdown to weight/volume even when
  // the food has a scalable serving. Null means "user has never picked",
  // which reads as false — the app keeps preferring servings until the
  // user opts out, matching every install that predates the field.
  @HiveField(39)
  bool? defaultToRawFoodUnits;
  // #1317: the day boundary, in minutes, this profile's tracked-day rows
  // are keyed by. Per-profile: the boundary is app-wide, but only the
  // active profile's rows move with it, so a profile that was inactive
  // when it changed still has its rows keyed by the old one. Activation
  // moves them from here and records the boundary they are keyed by now.
  // Null means no build since #1317 has touched the rows, which is every
  // profile that predates the field. Those builds keyed a row by the
  // wall-clock date of whatever logged it, so null reads as 0 (the
  // workout import aside; see `ensureTrackedDaysMatchEntries`).
  @HiveField(40)
  int? trackedDaysOffsetMinutes;
  // Set by [reconcileAppLocale] once the OS has been *seen* holding a per-app
  // language override — a value read from Android's picker, or the saved
  // language read back right after the migration push. Never set by the push
  // attempt alone: on platforms with no per-app override the push no-ops on
  // every launch and this stays null, so null means "the OS has not been
  // observed with an override yet", not "the push has not happened". Without
  // it, an override the user cleared in the OS picker is indistinguishable
  // from one that was never seeded, and gets silently pushed back on the next
  // launch. Reset to null when that clear is acted on, so a language picked
  // in the app afterwards whose push silently failed is retried rather than
  // read as a second clear. Device-wide, like selectedLocale: it is a fact
  // about the device.
  @HiveField(41)
  bool? localeSyncSeeded;
  // #1536: whether a tip from the Support page's tip jar has gone through on
  // this device. It only shows a "you left a tip" line on that page: text
  // only, unlocking nothing, never sent anywhere. Device-wide like the store
  // account that paid it, so it is absent from the personal-field overlay in
  // `ConfigDataSource._readMerged`; Reset profile data still clears it
  // (`DeleteAllUserDataUsecase`). Null means no tip.
  @HiveField(42)
  bool? hasLeftTip;
  // #1562: the names of the meals the user added next to breakfast, lunch,
  // dinner and snack, in the order they are listed. Null or empty, the
  // default, means none. Per profile, like the per-meal kcal shares. Fields
  // 43 to 55 are in use by open PRs.
  @HiveField(56)
  List<String>? extraMeals;
  // #1311: the equation the TDEE is estimated with, as an
  // `EnergyEquationEntity.key`. Personal, like the kcal adjustment, so it is
  // overlaid per profile in `ConfigDataSource._readMerged`. Null means the
  // user never chose and reads as IOM 2005, which every older config used; a
  // name this build does not know reads the same way.
  @HiveField(63)
  String? energyEquation;
  // #1642: whether meal section headers show the meal's energy target next
  // to what was eaten. Null means shown, as before the field existed.
  // Device-wide like the other view toggles, so it is absent from the
  // personal-field overlay in `ConfigDataSource._readMerged` and from the
  // backup's `goal_settings.json`. Field 55 because open changes claim
  // 43-54.
  @HiveField(55)
  bool? showMealKcalTargets;

  // #1250: whether this profile shares its recent foods with the device's
  // other profiles that have this on too, and sees theirs. Per-profile, so
  // no profile is opted in by a choice made in another one: it is part of
  // the personal-field overlay in `ConfigDataSource._readMerged`, and the
  // copy in the shared app box is never read. Null means off.
  @HiveField(66)
  bool? shareRecentFoods;
  // #531: the user's order of the charts on the Trends page, as `TrendsChart`
  // names. Null means the default order; `TrendsChart.resolveOrder` says how
  // unknown and missing names are read. The element type is open so that a
  // damaged entry cannot make the whole config unreadable. Device-wide like the other view
  // settings, so it is absent from the personal-field overlay in
  // `ConfigDataSource._readMerged` and from the backup's
  // `goal_settings.json`. Field 68 because open changes claim 43 to 67.
  @HiveField(68)
  List<dynamic>? trendsChartOrder;
  // #671: a daily kcal goal the user typed in, replacing the calculated one
  // (TDEE + weight-goal adjustment + [userKcalAdjustment]). Kcal burned by
  // logged activities is still added on top. Per-profile, like the other
  // goals. Null means "use the calculated goal", which is every install
  // that predates the field. [userKcalAdjustment] is kept while this is
  // set, so switching back restores the offset the user had.
  @HiveField(43)
  double? userFixedKcalGoal;

  // #1758: less spacing on Home and in the Diary. Device-wide like the other
  // display settings, so it is absent from the personal-field overlay in
  // `ConfigDataSource._readMerged`. Null means off.
  @HiveField(69)
  bool? compactLayout;

  // #642: macro goals as absolute grams instead of a split of the kcal goal.
  // Per profile, so all four are in the personal-field overlay in
  // `ConfigDataSource._readMerged`. Null or false means the split applies.
  // The grams are kept when the user switches back to the split, so
  // switching to grams again restores them. 43 is taken by #1553.
  @HiveField(44)
  bool? userMacroGoalsInGrams;
  @HiveField(45)
  double? userCarbGoalGrams;
  @HiveField(46)
  double? userProteinGoalGrams;
  @HiveField(47)
  double? userFatGoalGrams;
  // #749: the calorie target of chosen weekdays, in kcal, keyed by ISO
  // weekday (1 = Monday). A weekday that is not in the map uses the normal
  // goal, and null or an empty map means no schedule. Per profile, like the
  // other goals.
  @HiveField(70)
  Map<int, int>? weekdayKcalTargets;
  // #1356: the folder this profile's automatic export writes to, as the URI
  // the system's folder picker returned. Null means the export is off, which
  // is every profile that predates the field. Per-profile, so one profile's
  // diary never reaches a folder another profile picked. Not in the backup:
  // the access behind the URI ends with the install. (43 to 70 are taken by
  // open pull requests.)
  @HiveField(71)
  String? autoExportFolder;
  // #1356: how that export is doing (file name, last success, last error,
  // whether a change still waits), as `AutoExportSettingsEntity` reads and writes
  // it. Per-profile and not in the backup, like the folder.
  @HiveField(72)
  Map<String, String>? autoExportState;
  // #1312: whether calories, carbs and fat are shown. Null means shown, as
  // before the field existed. Device-wide like the other view toggles, so it
  // is absent from the personal-field overlay in
  // `ConfigDataSource._readMerged` and from the backup's
  // `goal_settings.json`. Field 64 because open changes claim 43 to 63.
  @HiveField(64)
  bool? showEnergyAndMacros;
  // #1674, #1293: whether this profile sends the totals of a day to an
  // address the user entered. Null means off, which is every profile that
  // predates the field. Per-profile, so one profile's totals never go where
  // another profile sends its own. The address and the secret are not here:
  // they are in the platform keystore (`DailyTotalsTargetStorage`), so no
  // export of this config can carry them.
  @HiveField(74)
  bool? dailyTotalsEnabled;
  // How that is going (last success, last error, days still to send), as
  // `DailyTotalsStatusEntity` reads and writes it. Per-profile like the switch.
  @HiveField(75)
  Map<String, String>? dailyTotalsState;
  // #1753: whether the You tab shows the BMI card. Device-wide like the other
  // display switches. Null means the user never touched it, which shows it.
  @HiveField(61)
  bool? showBmiCard;
  // #538: whether the daily reminder is left out on a day that already has
  // food logged. Device-wide, like the reminder itself. Null means no, so an
  // existing install keeps its reminder every day. Fields 43 to 61 are used
  // or reserved by open PRs.
  @HiveField(62)
  bool? reminderSkipsLoggedDays;

  // #1316: the goals set under Settings → Nutrient goals, keyed by
  // [NutrientGoalKeys]. Every tracked day created afterwards starts with
  // them; days that already exist keep the goals they have. Per profile,
  // like the kcal and macro goals (`ConfigDataSource._readMerged`). A
  // nutrient missing from the map uses its default reference value. Null
  // means the goals were never saved; an empty map that they were cleared.
  // Field 48 because 43–47 are claimed by goal fields in other open
  // changes.
  @HiveField(48)
  Map<String, double>? userNutrientGoals;

  // #1304: whether the custom trackers are switched on. Per profile
  // (`ConfigDataSource._readMerged`), as the trackers are, so that a second
  // person on the device does not get them by the first one's choice. Null
  // means off. Field 76 because open changes claim the ones up to it.
  @HiveField(76)
  bool? customTrackersEnabled;

  // Opt-in export of logged meals and water to Health Connect / Apple Health
  // (#103). Per-profile, like the import: each profile mirrors its own diary.
  @HiveField(52)
  bool? healthExportEnabled;
  @HiveField(53)
  DateTime? healthLastExportAt;
  // Diary day (`yyyy-MM-dd`) → fingerprint of what this app last wrote to
  // the store for it, with the absolute window it was written in; a day
  // that still hashes the same in the same window is left alone. Device-wide, unlike the two
  // above: the store is one person's, so the last profile to write a day
  // owns it (its id is part of the fingerprint).
  @HiveField(54)
  Map<String, String>? healthExportedDays;

  // #1716: the unit energy is shown in, an `EnergyUnit` index. Device-wide,
  // like [usesKilojoules], which is written along with it. Null means it was
  // never chosen since there are three units, so [usesKilojoules] decides.
  // Field 79 because open changes claim 77 and 78.
  @HiveField(79)
  int? energyUnitIndex;

  // #1756: whether the calorie goal goes by Apple Health's active energy
  // instead of the activity level. iOS only. Per profile, and in no backup:
  // the permission it needs belongs to the device. Null means off. Fields up
  // to 104 are used or reserved by open PRs.
  @HiveField(105)
  bool? activeEnergyGoalEnabled;
  // The last active energy read, with the day it is for, as
  // `ActiveEnergyOfDay` reads and writes it. Per profile like the switch.
  @HiveField(106)
  Map<String, String>? activeEnergyOfDay;

  ConfigDBO(
    this.hasAcceptedDisclaimer,
    this.hasAcceptedPolicy,
    this.hasAcceptedSendAnonymousData,
    this.selectedAppTheme, {
    this.usesImperialUnits = false,
    this.userKcalAdjustment,
    this.showActivityTracking,
    this.showMealMacros,
    this.notificationsEnabled,
    this.notificationHour,
    this.notificationMinute,
    this.selectedLocale,
    this.showMicronutrients,
    this.usesKilojoules,
    this.mealKcalSharesPct,
    this.customMealFormMode,
    this.dayStartOffsetHours,
    this.diarySortPreferences,
    this.nutrientPanelVisibility,
    this.dayStartOffsetMinutes,
    this.dailyWaterGoalMl,
    this.fastingWarningAcknowledged,
    this.useMaterialYou,
    this.accentColor,
    this.scannerPortraitLock,
    this.usesImperialFoodUnits,
    this.usesImperialHeightUnits,
    this.bodyWeightUnitIndex,
    this.foodSourceToggles,
    this.isDemoData,
    this.healthImportEnabled,
    this.healthWorkoutKcalMultiplier,
    this.healthLastImportAt,
    this.healthDeletedExternalIds,
    this.policyNoticeRevisionSeen,
    this.healthDeletedWorkouts,
    this.defaultToRawFoodUnits,
    this.trackedDaysOffsetMinutes,
    this.localeSyncSeeded,
    this.hasLeftTip,
    this.extraMeals,
    this.energyEquation,
    this.showMealKcalTargets,
    this.trendsChartOrder,
    this.userFixedKcalGoal,
    this.userMacroGoalsInGrams,
    this.userCarbGoalGrams,
    this.userProteinGoalGrams,
    this.userFatGoalGrams,
    this.weekdayKcalTargets,
    this.showBmiCard,
    this.reminderSkipsLoggedDays,
    this.userNutrientGoals,
    this.shareRecentFoods,
    this.compactLayout,
    this.customTrackersEnabled,
    this.autoExportFolder,
    this.autoExportState,
    this.showEnergyAndMacros,
    this.dailyTotalsEnabled,
    this.dailyTotalsState,
    this.healthExportEnabled,
    this.healthLastExportAt,
    this.healthExportedDays,
    this.energyUnitIndex,
    this.activeEnergyGoalEnabled,
    this.activeEnergyOfDay,
  });

  factory ConfigDBO.empty() =>
      ConfigDBO(false, false, false, AppThemeDBO.system);

  factory ConfigDBO.fromConfigEntity(ConfigEntity entity) => ConfigDBO(
    entity.hasAcceptedDisclaimer,
    entity.hasAcceptedPolicy,
    entity.hasAcceptedSendAnonymousData,
    AppThemeDBO.fromAppThemeEntity(entity.appTheme),
    usesImperialUnits: entity.usesImperialUnits,
    usesImperialFoodUnits: entity.usesImperialFoodUnits,
    usesImperialHeightUnits: entity.usesImperialHeightUnits,
    bodyWeightUnitIndex: entity.bodyWeightUnit.index,
  );

  factory ConfigDBO.fromJson(Map<String, dynamic> json) =>
      _$ConfigDBOFromJson(json);

  Map<String, dynamic> toJson() => _$ConfigDBOToJson(this);
}
