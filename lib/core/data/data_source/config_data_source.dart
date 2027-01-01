import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/dbo/app_theme_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/meal_order.dart';
import 'package:opennutritracker/core/utils/demo/demo_profile_name.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// Reads and writes the app config, which is split across two boxes:
///
/// - the **shared** [HiveDBProvider.appConfigBox] holds everything that is
///   a device-wide preference (theme, accent, language, units, energy unit,
///   notifications, anonymous-data consent, legal acceptances, and the
///   various view toggles), so it stays consistent whichever profile is
///   active;
/// - the **per-profile** [HiveDBProvider.configBox] holds the personal
///   nutrition goals (kcal adjustment, energy equation, macro split, per-meal
///   kcal shares, weekday calorie targets and the daily water goal), the extra
///   meals and the order of all meals (#1562), plus the health-import
///   settings (opt-in flag, calorie-credit multiplier, import watermark),
///   which differ from one profile to the next. The health settings belong
///   here because the activity box they write into is itself per-profile
///   ([HiveDBProvider.perProfileBoxNames]): each profile opts in for itself,
///   imports its own copy of a workout, and tracks its own watermark.
///   The boundary the profile's tracked-day rows are keyed by is here for
///   the same reason: the rows are per-profile too, as are the custom
///   trackers and the switch that shows them. So is `isDemoData`:
///   it says whether *this* profile holds sample data, and onboarding a
///   second profile must not take the demo-mode banner off the first. So
  ///   is the automatic export, whose folder belongs to one profile (#1356),
  ///   and whether the profile sends its daily totals to an address of its
  ///   own (#1674). The choice to share recent foods is here too, which each
  ///   profile makes for itself (#1250).
///
/// Reads merge the two — shared fields from the app box, personal fields
/// from the active profile's box. Writes store a detached copy of the merged
/// config into both boxes; because reads always source each field from its
/// authoritative box, the redundant copy in the other box is simply ignored,
/// so the two never disagree on a field that matters.
class ConfigDataSource {
  static const _configKey = "ConfigKey";

  final _log = Logger('ConfigDataSource');
  final HiveDBProvider _db;

  ConfigDataSource(this._db);

  Box<ConfigDBO> get _appBox => _db.appConfigBox;
  Box<ConfigDBO> get _profileBox => _db.configBox;

  /// Builds a detached config from the shared app box with the personal
  /// fields overlaid from the active profile's box. Detached (via JSON) so
  /// callers can't accidentally mutate a stored instance.
  ///
  /// Personal fields come exclusively from the active profile's box — if
  /// that box is absent (fresh profile or after a reset) they are cleared
  /// so stale values don't leak from the app box.
  ConfigDBO _readMerged() {
    final app = _appBox.get(_configKey);
    final profile = _profileBox.get(_configKey);
    final merged = app != null
        ? ConfigDBO.fromJson(app.toJson())
        : ConfigDBO.empty();
    if (profile != null) {
      merged.userKcalAdjustment = profile.userKcalAdjustment;
      merged.userFixedKcalGoal = profile.userFixedKcalGoal;
      merged.energyEquation = profile.energyEquation;
      merged.userCarbGoalPct = profile.userCarbGoalPct;
      merged.userProteinGoalPct = profile.userProteinGoalPct;
      merged.userFatGoalPct = profile.userFatGoalPct;
      merged.mealKcalSharesPct = profile.mealKcalSharesPct;
      merged.extraMeals = profile.extraMeals;
      merged.mealOrder = profile.mealOrder;
      merged.dailyWaterGoalMl = profile.dailyWaterGoalMl;
      merged.weekdayKcalTargets = profile.weekdayKcalTargets;
      merged.healthImportEnabled = profile.healthImportEnabled;
      merged.healthWorkoutKcalMultiplier = profile.healthWorkoutKcalMultiplier;
      merged.healthLastImportAt = profile.healthLastImportAt;
      merged.healthDeletedExternalIds = profile.healthDeletedExternalIds;
      merged.healthDeletedWorkouts = profile.healthDeletedWorkouts;
      merged.healthExportEnabled = profile.healthExportEnabled;
      merged.healthLastExportAt = profile.healthLastExportAt;
      merged.trackedDaysOffsetMinutes = profile.trackedDaysOffsetMinutes;
      merged.userMacroGoalsInGrams = profile.userMacroGoalsInGrams;
      merged.userCarbGoalGrams = profile.userCarbGoalGrams;
      merged.userProteinGoalGrams = profile.userProteinGoalGrams;
      merged.userFatGoalGrams = profile.userFatGoalGrams;
      merged.isDemoData = profile.isDemoData;
      merged.userNutrientGoals = profile.userNutrientGoals;
      merged.autoExportFolder = profile.autoExportFolder;
      merged.autoExportState = profile.autoExportState;
      merged.customTrackersEnabled = profile.customTrackersEnabled;
      merged.shareRecentFoods = profile.shareRecentFoods;
      merged.dailyTotalsEnabled = profile.dailyTotalsEnabled;
      merged.dailyTotalsState = profile.dailyTotalsState;
    } else {
      // Explicitly clear personal fields so they don't leak from the
      // app box after a profile reset. A fresh profile therefore reads as
      // opted out of the health import with no watermark of its own, which
      // is what it is.
      merged.userKcalAdjustment = null;
      merged.userFixedKcalGoal = null;
      merged.energyEquation = null;
      merged.userCarbGoalPct = null;
      merged.userProteinGoalPct = null;
      merged.userFatGoalPct = null;
      merged.mealKcalSharesPct = null;
      merged.extraMeals = null;
      merged.mealOrder = null;
      merged.dailyWaterGoalMl = null;
      merged.weekdayKcalTargets = null;
      merged.healthImportEnabled = null;
      merged.healthWorkoutKcalMultiplier = null;
      merged.healthLastImportAt = null;
      merged.healthDeletedExternalIds = null;
      merged.healthDeletedWorkouts = null;
      merged.healthExportEnabled = null;
      merged.healthLastExportAt = null;
      merged.trackedDaysOffsetMinutes = null;
      merged.userMacroGoalsInGrams = null;
      merged.userCarbGoalGrams = null;
      merged.userProteinGoalGrams = null;
      merged.userFatGoalGrams = null;
      merged.isDemoData = null;
      merged.userNutrientGoals = null;
      merged.autoExportFolder = null;
      merged.autoExportState = null;
      merged.customTrackersEnabled = null;
      merged.shareRecentFoods = null;
      merged.dailyTotalsEnabled = null;
      merged.dailyTotalsState = null;
    }
    return merged;
  }

  /// Persists [config] to both boxes. Each box gets its own detached copy so
  /// the same `HiveObject` instance is never shared between boxes.
  ///
  /// Both puts are started before either is awaited, deliberately.
  ///
  /// [_profileBox] resolves through [HiveDBProvider], which swaps the
  /// per-profile box in place when the user switches profiles. Awaiting the
  /// app-box put before resolving the profile box would leave a window for a
  /// switch to land between them, writing the two halves of one config into
  /// two different profiles (#944). Resolving and starting both in the same
  /// synchronous step closes it.
  ///
  /// The app box's copy leaves `isDemoData` out: a value there is how
  /// [dropStaleDemoFlags] knows an older build wrote it.
  Future<void> _writeBoth(ConfigDBO config) async {
    final app = _appBox.put(
      _configKey,
      ConfigDBO.fromJson(config.toJson())..isDemoData = null,
    );
    final profile = _profileBox.put(
      _configKey,
      ConfigDBO.fromJson(config.toJson()),
    );
    await Future.wait([app, profile]);
  }

  Future<bool> configInitialized() async =>
      _appBox.containsKey(_configKey) && _profileBox.containsKey(_configKey);

  Future<void> initializeConfig() async {
    if (!_appBox.containsKey(_configKey)) {
      await _appBox.put(_configKey, ConfigDBO.empty());
    }
    if (!_profileBox.containsKey(_configKey)) {
      await _profileBox.put(_configKey, ConfigDBO.empty());
    }
  }

  /// One-time upgrade path: an existing single-user install keeps all its
  /// settings in what is now the default profile's ConfigBox. On first launch
  /// after the split, seed the shared app box from it so the user's theme,
  /// language, units and so on carry across untouched.
  Future<void> migrateAppConfigFromProfile() async {
    if (_appBox.containsKey(_configKey)) return;
    final profile = _profileBox.get(_configKey);
    if (profile != null) {
      await _appBox.put(
        _configKey,
        ConfigDBO.fromJson(profile.toJson())..isDemoData = null,
      );
    }
  }

  /// One-time upgrade path for the demo flag. Older builds read it from the
  /// shared app box, and every settings write copied what they read into
  /// the active profile's box. A profile with real data could so end up
  /// with a `true` of its own, which nothing read until now, and would show
  /// the demo banner, whose button wipes the profile.
  ///
  /// Only a profile that still carries the name the seeder gave it keeps
  /// its flag. A demo profile the user renamed loses its banner, which is
  /// the safe way to be wrong. Runs while the app box holds a value, which
  /// this build never writes, and clears that value last, so an interrupted
  /// run starts over.
  Future<void> dropStaleDemoFlags() async {
    if (_appBox.get(_configKey)?.isDemoData == null) return;
    for (final profile in _db.profileBox.values.toList()) {
      if (profile.name == demoProfileName) continue;
      if (profile.id == _db.activeProfileId) {
        await _dropDemoFlag(_profileBox);
        continue;
      }
      try {
        final box = await _db.openScopedBox<ConfigDBO>(
          HiveDBProvider.configBoxName,
          profile.boxSuffix,
        );
        try {
          await _dropDemoFlag(box);
        } finally {
          await _db.closeScopedBox<ConfigDBO>(
            HiveDBProvider.configBoxName,
            profile.boxSuffix,
          );
        }
      } catch (error, stackTrace) {
        // Another profile's unreadable box must not stop the app starting
        // on this one.
        _log.warning(
          'Could not check a profile for a stale demo flag',
          error,
          stackTrace,
        );
      }
    }
    await _updateAppOnly((c) => c.isDemoData = null);
  }

  Future<void> _dropDemoFlag(Box<ConfigDBO> box) async {
    final stored = box.get(_configKey);
    if (stored?.isDemoData != true) return;
    await box.put(
      _configKey,
      ConfigDBO.fromJson(stored!.toJson())..isDemoData = false,
    );
  }

  Future<void> addConfig(ConfigDBO configDBO) async {
    _log.fine('Adding new config item to db');
    await _writeBoth(configDBO);
  }

  Future<void> _update(void Function(ConfigDBO config) mutate) async {
    final config = _readMerged();
    mutate(config);
    await _writeBoth(config);
  }

  Future<void> setConfigDisclaimer(bool hasAcceptedDisclaimer) async {
    await _update((c) => c.hasAcceptedDisclaimer = hasAcceptedDisclaimer);
  }

  Future<void> setConfigAcceptedAnonymousData(
    bool hasAcceptedAnonymousData,
  ) async {
    await _update(
      (c) => c.hasAcceptedSendAnonymousData = hasAcceptedAnonymousData,
    );
  }

  Future<void> setConfigAcceptedPolicy(bool hasAcceptedPolicy) async {
    await _update((c) => c.hasAcceptedPolicy = hasAcceptedPolicy);
  }

  /// Records that the user has been shown the policy-change notice for
  /// [revision]. Device-wide: it is not in [_readMerged]'s personal-field
  /// overlay, so it is read from the shared app box and a second profile is
  /// not notified again.
  Future<void> setConfigPolicyNoticeRevisionSeen(int revision) async {
    await _update((c) => c.policyNoticeRevisionSeen = revision);
  }

  Future<AppThemeDBO> getAppTheme() async => _readMerged().selectedAppTheme;

  Future<void> setConfigAppTheme(AppThemeDBO appTheme) async {
    await _update((c) => c.selectedAppTheme = appTheme);
  }

  Future<void> setConfigUsesImperialUnits(bool usesImperialUnits) async {
    await _update((c) => c.usesImperialUnits = usesImperialUnits);
  }

  Future<void> setConfigUsesImperialFoodUnits(bool usesImperial) async {
    // Mirror the legacy single flag to the food choice so a downgrade to an
    // older build (which only knows usesImperialUnits) still reads a coherent
    // value. Height and body weight can't be expressed by one bool, so they
    // don't mirror.
    await _update((c) {
      c.usesImperialFoodUnits = usesImperial;
      c.usesImperialUnits = usesImperial;
    });
  }

  Future<void> setConfigUsesImperialHeightUnits(bool usesImperial) async {
    await _update((c) => c.usesImperialHeightUnits = usesImperial);
  }

  Future<void> setConfigBodyWeightUnitIndex(int index) async {
    await _update((c) => c.bodyWeightUnitIndex = index);
  }

  Future<double> getKcalAdjustment() async =>
      _readMerged().userKcalAdjustment ?? 0;

  Future<void> setConfigKcalAdjustment(double kcalAdjustment) async {
    await _update((c) => c.userKcalAdjustment = kcalAdjustment);
  }

  /// Sets the fixed daily kcal goal (#671), or clears it with null so the
  /// calculated goal applies again.
  Future<void> setConfigFixedKcalGoal(double? kcal) async {
    await _update((c) => c.userFixedKcalGoal = kcal);
  }

  Future<void> setConfigEnergyEquation(String? equationKey) async {
    await _update((c) => c.energyEquation = equationKey);
  }

  Future<void> setConfigCarbGoalPct(double carbGoalPct) async {
    await _update((c) => c.userCarbGoalPct = carbGoalPct);
  }

  Future<void> setConfigProteinGoalPct(double proteinGoalPct) async {
    await _update((c) => c.userProteinGoalPct = proteinGoalPct);
  }

  Future<void> setConfigFatGoalPct(double fatGoalPct) async {
    await _update((c) => c.userFatGoalPct = fatGoalPct);
  }

  /// #642: stores absolute macro goals and switches to them, in one write.
  Future<void> setConfigMacroGoalGrams(
    double carbGrams,
    double proteinGrams,
    double fatGrams,
  ) async {
    await _update((c) {
      c.userMacroGoalsInGrams = true;
      c.userCarbGoalGrams = carbGrams;
      c.userProteinGoalGrams = proteinGrams;
      c.userFatGoalGrams = fatGrams;
    });
  }

  /// #642: switches between gram goals and the percentage split. The gram
  /// values are kept either way, so switching back restores them.
  Future<void> setConfigMacroGoalsInGrams(bool inGrams) async {
    await _update((c) => c.userMacroGoalsInGrams = inGrams);
  }

  Future<void> setConfigShowActivityTracking(bool show) async {
    await _update((c) => c.showActivityTracking = show);
  }

  Future<void> setConfigShowMealMacros(bool show) async {
    await _update((c) => c.showMealMacros = show);
  }

  Future<void> setConfigShowBmiCard(bool show) async {
    await _update((c) => c.showBmiCard = show);
  }

  Future<void> setConfigShowEnergyAndMacros(bool show) async {
    await _update((c) => c.showEnergyAndMacros = show);
  }

  Future<void> setConfigShowMealKcalTargets(bool show) async {
    await _update((c) => c.showMealKcalTargets = show);
  }

  Future<void> setNotificationsEnabled(bool enabled) async {
    await _update((c) => c.notificationsEnabled = enabled);
  }

  Future<void> setNotificationTime(int hour, int minute) async {
    await _update((c) {
      c.notificationHour = hour;
      c.notificationMinute = minute;
    });
  }

  Future<void> setReminderSkipsLoggedDays(bool skips) async {
    await _update((c) => c.reminderSkipsLoggedDays = skips);
  }

  Future<String?> getSelectedLocale() async {
    final raw = _readMerged().selectedLocale;
    // Backward-compat: the project used to ship Czech as 'cz' (non-standard).
    // It was renamed to the BCP-47 code 'cs' so iOS surfaces it correctly in
    // its system language picker. Migrate any stored 'cz' value silently so
    // existing users keep their language preference across the rename.
    if (raw == 'cz') return 'cs';
    return raw;
  }

  Future<void> setSelectedLocale(String? locale) async {
    await _update((c) => c.selectedLocale = locale);
  }

  Future<bool> getLocaleSyncSeeded() async {
    return _readMerged().localeSyncSeeded ?? false;
  }

  Future<void> setLocaleSyncSeeded() async {
    await _update((c) => c.localeSyncSeeded = true);
  }

  Future<void> clearLocaleSyncSeeded() async {
    await _update((c) => c.localeSyncSeeded = null);
  }

  /// Whether a tip has gone through on this device (#1536).
  ///
  /// Read and written on the shared app box alone, never through
  /// [_readMerged] / [_writeBoth]: a payment can complete while a profile
  /// switch has the per-profile box closed, and recording it must not fail
  /// then. The stale copy [_writeBoth] leaves in a profile box is ignored —
  /// this field is not in the personal-field overlay — and the next
  /// [_update] copies the app box's value over it.
  Future<bool> getHasLeftTip() async =>
      _appBox.get(_configKey)?.hasLeftTip ?? false;

  Future<void> setHasLeftTip() => _updateAppOnly((c) => c.hasLeftTip = true);

  Future<void> clearHasLeftTip() => _updateAppOnly((c) => c.hasLeftTip = null);

  Future<void> _updateAppOnly(void Function(ConfigDBO config) mutate) async {
    final stored = _appBox.get(_configKey);
    final config = stored != null
        ? ConfigDBO.fromJson(stored.toJson())
        : ConfigDBO.empty();
    mutate(config);
    await _appBox.put(_configKey, config);
  }

  Future<void> setConfigShowMicronutrients(bool show) async {
    await _update((c) => c.showMicronutrients = show);
  }

  /// Writes the older kJ switch as well, which is what an app version from
  /// before the third unit reads. Wh is kcal there.
  Future<void> setConfigEnergyUnit(EnergyUnit energyUnit) async {
    await _update((c) {
      c.energyUnitIndex = energyUnit.index;
      c.usesKilojoules = energyUnit == EnergyUnit.kJ;
    });
  }

  Future<void> setConfigDefaultToRawFoodUnits(bool value) async {
    await _update((c) => c.defaultToRawFoodUnits = value);
  }

  Future<void> setConfigShareRecentFoods(bool value) async {
    await _update((c) => c.shareRecentFoods = value);
  }

  /// Whether the profile that owns [profileBox], which need not be the
  /// active one, shares its recent foods (#1250).
  static bool sharesRecentFoods(Box<ConfigDBO> profileBox) =>
      profileBox.get(_configKey)?.shareRecentFoods ?? false;

  Future<void> setConfigCompactLayout(bool value) async {
    await _update((c) => c.compactLayout = value);
  }

  Future<void> setConfigMealKcalSharesPct(Map<String, int> shares) async {
    // Copy into a fresh map so Hive sees a distinct object reference on save.
    await _update((c) => c.mealKcalSharesPct = Map<String, int>.from(shares));
  }

  /// Replaces the extra meals (#1562) and the order of all meals with those
  /// of [meals]. Touches no entry: one in a meal that is no longer listed
  /// keeps that meal's name.
  ///
  /// A meal of [renames] (old key to new name) keeps its sort order in the
  /// Diary. The old name keeps it too: these preferences are shared by all
  /// profiles, and another one can have a meal of that name.
  ///
  /// The config is stored in two boxes. When only one of the writes fails,
  /// the other is undone, so the list never has a name the entries do not.
  Future<void> setConfigMeals(
    List<IntakeTypeEntity> meals, {
    Map<String, String> renames = const {},
  }) async {
    final before = _readMerged();
    try {
      await _update((c) {
        _putMeals(c, meals);
        final sorts = c.diarySortPreferences;
        if (sorts == null) return;
        final newKeys = {
          for (final name in renames.values) IntakeTypeEntity.extra(name).key,
        };
        c.diarySortPreferences = {
          for (final MapEntry(:key, :value) in sorts.entries)
            if (!newKeys.contains(key)) key: value,
          for (final MapEntry(:key, :value) in renames.entries)
            IntakeTypeEntity.extra(value).key:
                ?sorts[IntakeTypeEntity.extra(key).key],
        };
      });
    } catch (_) {
      try {
        await _update(
          (c) => c
            ..extraMeals = before.extraMeals
            ..mealOrder = before.mealOrder
            ..diarySortPreferences = before.diarySortPreferences,
        );
      } catch (e, stackTrace) {
        _log.severe('Putting the meals back failed', e, stackTrace);
      }
      rethrow;
    }
  }

  /// Adds the [meals] of a restored backup that are not there yet, see
  /// [MealOrder.merge]. In one write, so it cannot drop one added in between.
  Future<void> addConfigMeals(List<IntakeTypeEntity> meals) async {
    await _update(
      (c) => _putMeals(
        c,
        MealOrder.merge(
          MealOrder.resolve(c.mealOrder, c.extraMeals ?? const []),
          meals,
        ),
      ),
    );
  }

  /// The names go in the same order, for a build that knows only them.
  static void _putMeals(ConfigDBO config, List<IntakeTypeEntity> meals) {
    config.extraMeals = ExtraMealName.cleanAll(MealOrder.namesOf(meals));
    config.mealOrder = MealOrder.toStored(meals);
  }

  Future<String?> getCustomMealFormMode() async =>
      _readMerged().customMealFormMode;

  Future<void> setCustomMealFormMode(String mode) async {
    await _update((c) => c.customMealFormMode = mode);
  }

  Future<Map<String, int>?> getDiarySortPreferences() async {
    final stored = _readMerged().diarySortPreferences;
    if (stored == null) return null;
    // Eagerly copy into a concrete Map<String, int> rather than handing back
    // a lazy cast view that could throw on access.
    return Map<String, int>.from(stored);
  }

  Future<void> setDiarySortPreference(String mealKey, int sortIndex) async {
    await _update((c) {
      final current = c.diarySortPreferences;
      c.diarySortPreferences = <String, int>{
        if (current != null) ...Map<String, int>.from(current),
        mealKey: sortIndex,
      };
    });
  }

  Future<void> setConfigNutrientPanelVisibility(
    Map<String, bool> visibility,
  ) async {
    // Persist a defensive copy — a caller-owned map mutating later would
    // otherwise silently change the saved value.
    await _update(
      (c) => c.nutrientPanelVisibility = Map<String, bool>.from(visibility),
    );
  }

  Future<void> setConfigTrendsChartOrder(List<String> chartNames) async {
    await _update((c) => c.trendsChartOrder = List.of(chartNames));
  }

  Future<void> setConfigDayStartOffsetHours(int hours) async {
    await _update((c) => c.dayStartOffsetHours = hours);
  }

  Future<void> setConfigDayStartOffsetMinutes(int minutes) async {
    await _update((c) => c.dayStartOffsetMinutes = minutes);
  }

  /// Sets both halves of the day boundary in one write.
  ///
  /// Like every setter here, the new value is in the box before the
  /// returned future is first awaited (see [_writeBoth]);
  /// `moveDayBoundary` relies on that to regroup the tracked-day rows in
  /// the same synchronous step (#1317).
  Future<void> setConfigDayStartOffset(int hours, int minutes) async {
    await _update((c) {
      c.dayStartOffsetHours = hours;
      c.dayStartOffsetMinutes = minutes;
    });
  }

  /// Records the day boundary the active profile's tracked-day rows are
  /// now keyed by (#1317). See [ConfigDBO.trackedDaysOffsetMinutes].
  ///
  /// In the box before the returned future is first awaited, like the
  /// boundary itself, so the rows and this record change in one step.
  Future<void> setConfigTrackedDaysOffsetMinutes(int minutes) async {
    await _update((c) => c.trackedDaysOffsetMinutes = minutes);
  }

  /// Records whether the active profile sends its daily totals, and how that
  /// is going (#1674). See [ConfigDBO.dailyTotalsEnabled].
  Future<void> setDailyTotals(bool? enabled, Map<String, String>? state) =>
      _update((c) {
        c.dailyTotalsEnabled = enabled;
        c.dailyTotalsState = state;
      });

  /// Records the active profile's automatic export (#1356). See
  /// [ConfigDBO.autoExportFolder].
  Future<void> setAutoExport(String? folder, Map<String, String>? state) =>
      _update((c) {
        c.autoExportFolder = folder;
        c.autoExportState = state;
      });

  Future<void> setConfigDailyWaterGoalMl(int goalMl) async {
    await _update((c) => c.dailyWaterGoalMl = goalMl);
  }

  /// Replaces the active profile's nutrient goals (#1316). An empty map is
  /// kept as one: the user saved with no goal of their own for any
  /// nutrient, which differs from null, never saved.
  Future<void> setConfigUserNutrientGoals(Map<String, double> goals) async {
    await _update((c) => c.userNutrientGoals = Map<String, double>.from(goals));
  }

  /// Stores the calorie targets of chosen weekdays (#749). An empty map
  /// turns the schedule off.
  Future<void> setConfigWeekdayKcalTargets(Map<int, int> targets) async {
    await _update((c) => c.weekdayKcalTargets = Map<int, int>.from(targets));
  }

  /// Replaces every per-profile goal at once, as a restore from a backup
  /// does (#1363). One write, so the goals cannot end up half restored. A
  /// null clears that override and the app falls back to its default.
  Future<void> setConfigGoalSettings({
    required double? kcalAdjustment,
    required double? fixedKcalGoal,
    required String? energyEquation,
    required double? carbGoalPct,
    required double? proteinGoalPct,
    required double? fatGoalPct,
    required Map<String, int>? mealKcalSharesPct,
    required int? dailyWaterGoalMl,
    required bool? macroGoalsInGrams,
    required double? carbGoalGrams,
    required double? proteinGoalGrams,
    required double? fatGoalGrams,
    required Map<String, double>? nutrientGoals,
    required Map<int, int>? weekdayKcalTargets,
  }) async {
    await _update((c) {
      c.userKcalAdjustment = kcalAdjustment;
      c.userFixedKcalGoal = fixedKcalGoal;
      c.energyEquation = energyEquation;
      c.userCarbGoalPct = carbGoalPct;
      c.userProteinGoalPct = proteinGoalPct;
      c.userFatGoalPct = fatGoalPct;
      c.mealKcalSharesPct = mealKcalSharesPct == null
          ? null
          : Map<String, int>.from(mealKcalSharesPct);
      c.dailyWaterGoalMl = dailyWaterGoalMl;
      c.userMacroGoalsInGrams = macroGoalsInGrams;
      c.userCarbGoalGrams = carbGoalGrams;
      c.userProteinGoalGrams = proteinGoalGrams;
      c.userFatGoalGrams = fatGoalGrams;
      // An empty map stays one: cleared, not never set (#1316).
      c.userNutrientGoals = nutrientGoals == null
          ? null
          : Map<String, double>.from(nutrientGoals);
      c.weekdayKcalTargets = weekdayKcalTargets == null
          ? null
          : Map<int, int>.from(weekdayKcalTargets);
    });
  }

  /// Shows or hides the active profile's custom trackers (#1304). What was
  /// logged on them stays stored either way.
  Future<void> setConfigCustomTrackersEnabled(bool enabled) async {
    await _update((c) => c.customTrackersEnabled = enabled);
  }

  Future<void> setFastingWarningAcknowledged(bool acknowledged) async {
    await _update((c) => c.fastingWarningAcknowledged = acknowledged);
  }

  Future<void> setIsDemoData(bool isDemoData) async {
    await _update((c) => c.isDemoData = isDemoData);
  }

  Future<void> setConfigUseMaterialYou(bool useMaterialYou) async {
    await _update((c) => c.useMaterialYou = useMaterialYou);
  }

  Future<void> setConfigAccentColor(int? value) async {
    await _update((c) => c.accentColor = value);
  }

  Future<void> setConfigScannerPortraitLock(bool value) async {
    await _update((c) => c.scannerPortraitLock = value);
  }

  /// Per-source enable flags for the food search, keyed by backend
  /// food_source code. Null means the user never touched the setting —
  /// every source is enabled. Returned as a defensive copy.
  Future<Map<String, bool>?> getFoodSourceToggles() async {
    final stored = _readMerged().foodSourceToggles;
    if (stored == null) return null;
    return Map<String, bool>.from(stored);
  }

  Future<void> setConfigFoodSourceToggles(Map<String, bool> toggles) async {
    // Copy into a fresh map so Hive sees a distinct object reference on save.
    await _update((c) => c.foodSourceToggles = Map<String, bool>.from(toggles));
  }

  Future<void> setConfigHealthImportEnabled(bool enabled) async {
    await _update((c) => c.healthImportEnabled = enabled);
  }

  Future<void> setConfigHealthWorkoutKcalMultiplier(double multiplier) async {
    await _update((c) => c.healthWorkoutKcalMultiplier = multiplier);
  }

  Future<void> setConfigHealthLastImportAt(DateTime? importedAt) async {
    await _update((c) => c.healthLastImportAt = importedAt);
  }

  Future<void> setConfigHealthExportEnabled(bool enabled) async {
    await _update((c) => c.healthExportEnabled = enabled);
  }

  Future<void> setConfigHealthLastExportAt(DateTime? exportedAt) async {
    await _update((c) => c.healthLastExportAt = exportedAt);
  }

  /// Records [fingerprint] as what the store now holds for [day]; null
  /// forgets the day.
  Future<void> setConfigHealthExportedDay(
    String day,
    String? fingerprint,
  ) async {
    await _update((c) {
      final days = {...?c.healthExportedDays};
      if (fingerprint == null) {
        days.remove(day);
      } else {
        days[day] = fingerprint;
      }
      c.healthExportedDays = days;
    });
  }

  /// [setConfigHealthExportedDay] for several days in one write.
  Future<void> setConfigHealthExportedDays(
    Map<String, String> fingerprints,
  ) async {
    await _update(
      (c) => c.healthExportedDays = {...?c.healthExportedDays, ...fingerprints},
    );
  }

  /// Records that the imported workout behind [externalId], which started at
  /// [startedAt], was deleted — so the importer stops re-creating it.
  ///
  /// [startedAt] is the workout's own start time rather than the moment of
  /// deletion, because it is what the import window is compared against: the
  /// tombstone stops being useful when the *workout* falls out of range, not
  /// when the deletion does. Writes a fresh map so Hive sees a distinct object
  /// reference on save.
  Future<void> addConfigHealthDeletedWorkout(
    String externalId,
    DateTime startedAt,
  ) async {
    await _update((c) {
      final current = datedHealthDeletions(c);
      if (current[externalId] == startedAt) return;
      c.healthDeletedWorkouts = {...current, externalId: startedAt};
      c.healthDeletedExternalIds = null;
    });
  }

  /// Adds the deletions of a restored backup to the ones on this device
  /// (#1422). Nothing already here is dropped, and a key known to both keeps
  /// the later date, which is the one that protects for longer.
  Future<void> mergeConfigHealthDeletedWorkouts(
    Map<String, DateTime> restored,
  ) async {
    if (restored.isEmpty) return;
    await _update((c) {
      final merged = {...datedHealthDeletions(c)};
      for (final MapEntry(:key, :value) in restored.entries) {
        final current = merged[key];
        if (current == null || value.isAfter(current)) merged[key] = value;
      }
      c.healthDeletedWorkouts = merged;
      c.healthDeletedExternalIds = null;
    });
  }

  /// Drops tombstones for workouts that started before [cutoff].
  ///
  /// Those can never match again — the platform will not return them for any
  /// window a future import asks for — so they are dead weight rather than
  /// protection. See `ConfigEntity.oldestUsefulTombstone` for how the caller
  /// arrives at [cutoff]. A no-op when nothing is stale, so the common case
  /// costs no write.
  Future<void> pruneConfigHealthDeletedWorkouts(DateTime cutoff) async {
    await _update((c) {
      final current = datedHealthDeletions(c);
      final kept = <String, DateTime>{
        for (final entry in current.entries)
          if (!entry.value.isBefore(cutoff)) entry.key: entry.value,
      };
      if (kept.length == current.length && c.healthDeletedExternalIds == null) {
        return;
      }
      c.healthDeletedWorkouts = kept;
      c.healthDeletedExternalIds = null;
    });
  }

  /// The dated tombstones, with any undated legacy ids folded in.
  ///
  /// Before #768 a tombstone was an id with no date, so there is nothing to
  /// compare a legacy entry against. It is dated *now* instead, which keeps it
  /// for one more full window and then lets it drain — erring toward keeping a
  /// deletion honoured, which is the direction that cannot annoy anyone.
  ///
  /// Only installs from before #651 shipped can carry any. The folding can
  /// go once no dev build predates it; the dated map is still needed.
  static Map<String, DateTime> datedHealthDeletions(ConfigDBO config) {
    final dated = config.healthDeletedWorkouts ?? const <String, DateTime>{};
    final legacy = config.healthDeletedExternalIds;
    if (legacy == null || legacy.isEmpty) return dated;
    final now = DateTime.now();
    return {for (final id in legacy) id: now, ...dated};
  }

  Future<ConfigDBO> getConfig() async => _readMerged();

  /// [getConfig] without the yield, for a caller that has to read the
  /// config and write what depends on it before any other code runs
  /// (#1317).
  ConfigDBO getConfigNow() => _readMerged();

  Future<bool> getHasAcceptedAnonymousData() async =>
      _readMerged().hasAcceptedSendAnonymousData;
}
