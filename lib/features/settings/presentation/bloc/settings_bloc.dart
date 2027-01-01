import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/domain/entity/nutrient_goal_keys.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/refresh_today_goals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/set_day_boundary_usecase.dart';
import 'package:opennutritracker/core/utils/app_const.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

part 'settings_event.dart';

part 'settings_state.dart';

class SettingsBloc extends Bloc<SettingsEvent, SettingsState> {
  final log = Logger('SettingsBloc');

  /// Counts the loads, which run side by side: only the latest may show its
  /// result, or a slow one would bring back older settings.
  int _latestLoad = 0;

  final GetConfigUsecase _getConfigUsecase;
  final AddConfigUsecase _addConfigUsecase;
  final AddTrackedDayUsecase _addTrackedDayUsecase;
  final GetKcalGoalUsecase _getKcalGoalUsecase;
  final GetMacroGoalUsecase _getMacroGoalUsecase;
  final RemoteSearchCacheDataSource _cachedOffMealDataSource;
  // #173: needed so the Calculations dialog can pre-fill its
  // fibre / sat-fat / sugar sliders with the user's existing per-day
  // overrides rather than always starting from defaults.
  final GetTrackedDayUsecase _getTrackedDayUsecase;
  final SetDayBoundaryUsecase _setDayBoundaryUsecase;

  SettingsBloc(
    this._getConfigUsecase,
    this._addConfigUsecase,
    this._addTrackedDayUsecase,
    this._getKcalGoalUsecase,
    this._getMacroGoalUsecase,
    this._cachedOffMealDataSource,
    this._getTrackedDayUsecase,
    this._setDayBoundaryUsecase,
  ) : super(SettingsInitial()) {
    Future<void> loadSettings(int load, Emitter<SettingsState> emit) async {
      final userConfig = await _getConfigUsecase.getConfig();
      final appVersion = await AppConst.getVersionNumber();
      final usesImperialUnits = userConfig.usesImperialUnits;
      final offCacheCount = _cachedOffMealDataSource.count;
      final offCacheSizeBytes = await _cachedOffMealDataSource
          .getStorageSizeBytes();

      if (load != _latestLoad) return;
      emit(
        SettingsLoadedState(
          appVersion,
          userConfig.hasAcceptedSendAnonymousData,
          userConfig.appTheme,
          usesImperialUnits,
          usesImperialFoodUnits: userConfig.usesImperialFoodUnits,
          usesImperialHeightUnits: userConfig.usesImperialHeightUnits,
          bodyWeightUnit: userConfig.bodyWeightUnit,
          showActivityTracking: userConfig.showActivityTracking,
          showMealMacros: userConfig.showMealMacros,
          showBmiCard: userConfig.showBmiCard,
          showEnergyAndMacros: userConfig.showEnergyAndMacros,
          showMealKcalTargets: userConfig.showMealKcalTargets,
          notificationsEnabled: userConfig.notificationsEnabled,
          notificationHour: userConfig.notificationHour,
          notificationMinute: userConfig.notificationMinute,
          reminderSkipsLoggedDays: userConfig.reminderSkipsLoggedDays,
          selectedLocale: userConfig.selectedLocale,
          offCacheCount: offCacheCount,
          offCacheSizeBytes: offCacheSizeBytes,
          showMicronutrients: userConfig.showMicronutrients,
          energyUnit: userConfig.energyUnit,
          dayStartOffsetHours: userConfig.dayStartOffsetHours,
          dayStartOffsetMinutes: userConfig.dayStartOffsetMinutes,
          useMaterialYou: userConfig.useMaterialYou,
          accentColor: userConfig.accentColor,
          isDemoData: userConfig.isDemoData,
          healthImportEnabled: userConfig.healthImportEnabled,
          healthWorkoutKcalMultiplier: userConfig.healthWorkoutKcalMultiplier,
          defaultToRawFoodUnits: userConfig.defaultToRawFoodUnits,
          customTrackersEnabled: userConfig.customTrackersEnabled,
          streakRestDays: userConfig.streakRestDays,
          energyEquation: userConfig.energyEquation,
        ),
      );
    }

    on<LoadSettingsEvent>((event, emit) async {
      final load = ++_latestLoad;
      emit(SettingsLoadingState());
      try {
        await loadSettings(load, emit);
      } catch (error, stackTrace) {
        log.severe('Loading the settings failed', error, stackTrace);
        // Caught here, it no longer reaches crash reports on its own.
        Sentry.captureException(error, stackTrace: stackTrace);
        if (load == _latestLoad) emit(SettingsFailedState());
      }
    });
  }

  Future<void> clearOffCache() async {
    await _cachedOffMealDataSource.clear();
    add(LoadSettingsEvent());
  }

  Future<void> setHasAcceptedAnonymousData(bool hasAcceptedAnonymousData) {
    return _addConfigUsecase.setConfigHasAcceptedAnonymousData(
      hasAcceptedAnonymousData,
    );
  }

  Future<void> setAppTheme(AppThemeEntity appTheme) {
    return _addConfigUsecase.setConfigAppTheme(appTheme);
  }

  Future<void> setUsesImperialUnits(bool usesImperialUnits) {
    return _addConfigUsecase.setConfigUsesImperialUnits(usesImperialUnits);
  }

  Future<void> setUsesImperialFoodUnits(bool usesImperial) {
    return _addConfigUsecase.setConfigUsesImperialFoodUnits(usesImperial);
  }

  Future<void> setUsesImperialHeightUnits(bool usesImperial) {
    return _addConfigUsecase.setConfigUsesImperialHeightUnits(usesImperial);
  }

  Future<void> setBodyWeightUnit(BodyWeightUnit unit) {
    return _addConfigUsecase.setConfigBodyWeightUnit(unit);
  }

  Future<void> setShowActivityTracking(bool showActivityTracking) {
    return _addConfigUsecase.setConfigShowActivityTracking(
      showActivityTracking,
    );
  }

  Future<void> setCustomTrackersEnabled(bool enabled) {
    return _addConfigUsecase.setConfigCustomTrackersEnabled(enabled);
  }

  Future<void> setStreakRestDays(bool enabled) {
    return _addConfigUsecase.setConfigStreakRestDays(enabled);
  }

  Future<void> setHealthImportEnabled(bool enabled) {
    return _addConfigUsecase.setConfigHealthImportEnabled(enabled);
  }

  /// Persists the share of an imported workout's reported energy that counts
  /// toward the daily goal, as a fraction. Applies to future imports only —
  /// activities already filed keep the calories they were written with.
  Future<void> setHealthWorkoutKcalMultiplier(double multiplier) {
    return _addConfigUsecase.setConfigHealthWorkoutKcalMultiplier(multiplier);
  }

  Future<void> setHealthExportEnabled(bool enabled) {
    return _addConfigUsecase.setConfigHealthExportEnabled(enabled);
  }

  Future<void> setShowMealMacros(bool showMealMacros) {
    return _addConfigUsecase.setConfigShowMealMacros(showMealMacros);
  }

  Future<void> setShowBmiCard(bool showBmiCard) {
    return _addConfigUsecase.setConfigShowBmiCard(showBmiCard);
  }

  Future<void> setShowEnergyAndMacros(bool show) {
    return _addConfigUsecase.setConfigShowEnergyAndMacros(show);
  }

  Future<void> setShowMealKcalTargets(bool show) {
    return _addConfigUsecase.setConfigShowMealKcalTargets(show);
  }

  Future<void> setSelectedLocale(String? locale) =>
      _addConfigUsecase.setSelectedLocale(locale);

  Future<void> setShowMicronutrients(bool show) {
    return _addConfigUsecase.setConfigShowMicronutrients(show);
  }

  Future<void> setEnergyUnit(EnergyUnit energyUnit) {
    return _addConfigUsecase.setConfigEnergyUnit(energyUnit);
  }

  Future<void> setDefaultToRawFoodUnits(bool value) {
    return _addConfigUsecase.setConfigDefaultToRawFoodUnits(value);
  }

  Future<void> setCompactLayout(bool value) {
    return _addConfigUsecase.setConfigCompactLayout(value);
  }

  Future<void> setUseMaterialYou(bool useMaterialYou) {
    return _addConfigUsecase.setConfigUseMaterialYou(useMaterialYou);
  }

  Future<void> setAccentColor(int? value) {
    return _addConfigUsecase.setConfigAccentColor(value);
  }

  Future<Map<String, int>?> getDiarySortPreferences() async {
    final config = await _getConfigUsecase.getConfig();
    return config.diarySortPreferences;
  }

  Future<void> setDiarySortPreference(String mealKey, int sortIndex) async {
    await _addConfigUsecase.setDiarySortPreference(mealKey, sortIndex);
  }

  // #139: persist the configurable diary day boundary — hours 0-23 and,
  // since the follow-up, minutes 0-59 so shift workers on 04:30 (or
  // 03:45) can be exact. One write that also moves the tracked-day rows
  // onto the days their entries are now listed under (#1317).
  //
  // The move can make another date the logical today, so that day's row
  // gets the live goals (#1441). Profiles that are not active are caught
  // up by SwitchProfileUsecase when they are opened.
  Future<void> setDayStartOffset(int hours, int minutes) async {
    final startedOn = ProfileStamp.now();
    await _setDayBoundaryUsecase.setDayBoundary(hours, minutes);
    await withTrackedDayLockOnProfile(
      RefreshTodayGoalsUsecase(
        _getConfigUsecase,
        _addTrackedDayUsecase,
        _getKcalGoalUsecase,
        _getMacroGoalUsecase,
      ).refreshTodayGoals,
      startedOn: startedOn,
    );
  }

  Future<int> getDayStartOffsetHours() async {
    final config = await _getConfigUsecase.getConfig();
    return config.dayStartOffsetHours;
  }

  Future<int> getDayStartOffsetMinutes() async {
    final config = await _getConfigUsecase.getConfig();
    return config.dayStartOffsetMinutes;
  }

  Future<double> getKcalAdjustment() async {
    final config = await _getConfigUsecase.getConfig();
    return config.userKcalAdjustment ?? 0;
  }

  Future<double?> getUserCarbGoalPct() async {
    final config = await _getConfigUsecase.getConfig();
    return config.userCarbGoalPct;
  }

  Future<double?> getUserProteinGoalPct() async {
    final config = await _getConfigUsecase.getConfig();
    return config.userProteinGoalPct;
  }

  Future<double?> getUserFatGoalPct() async {
    final config = await _getConfigUsecase.getConfig();
    return config.userFatGoalPct;
  }

  Future<void> setKcalAdjustment(double kcalAdjustment) async {
    await _addConfigUsecase.setConfigKcalAdjustment(kcalAdjustment);
  }

  /// The fixed daily kcal goal (#671), or null when the goal is calculated.
  Future<double?> getFixedKcalGoal() async {
    final config = await _getConfigUsecase.getConfig();
    return config.userFixedKcalGoal;
  }

  /// Null clears the fixed goal, so the calculated goal applies again.
  Future<void> setFixedKcalGoal(double? kcal) async {
    await _addConfigUsecase.setConfigFixedKcalGoal(kcal);
  }

  Future<void> setEnergyEquation(EnergyEquationEntity equation) async {
    await _addConfigUsecase.setConfigEnergyEquation(equation);
  }

  Future<int?> getDailyWaterGoalMl() async {
    final config = await _getConfigUsecase.getConfig();
    return config.dailyWaterGoalMl;
  }

  Future<void> setDailyWaterGoalMl(int goalMl) async {
    await _addConfigUsecase.setConfigDailyWaterGoalMl(goalMl);
  }

  /// Under the tracked-day lock, like [setMacroGramGoals]: a writer reads
  /// the goals for a new row and records their mode in separate steps, and a
  /// change in between would file percentage goals as grams or the reverse
  /// (#642).
  Future<void> setMacroGoals(
    double carbGoalPct,
    double proteinGoalPct,
    double fatGoalPct,
  ) async {
    await withTrackedDayLockOnProfile(() async {
      await _addConfigUsecase.setConfigMacroGoalPct(
        carbGoalPct.toInt() / 100,
        proteinGoalPct.toInt() / 100,
        fatGoalPct.toInt() / 100,
      );
      // Saving a split switches gram goals off (#642). The grams are kept,
      // so switching to grams again restores them.
      await _addConfigUsecase.setConfigMacroGoalsInGrams(false);
    });
  }

  /// #642: whether gram macro goals are in effect, and the stored grams
  /// (kept while the split is in use). Stored grams that are not valid read
  /// as null, so the dialog starts from the split instead.
  Future<({bool inGrams, MacroGrams? grams})> getMacroGramGoals() async {
    final config = await _getConfigUsecase.getConfig();
    final carbs = config.userCarbGoalGrams;
    final protein = config.userProteinGoalGrams;
    final fat = config.userFatGoalGrams;
    final stored =
        MacroGramGoals.isValidGrams(carbs) &&
            MacroGramGoals.isValidGrams(protein) &&
            MacroGramGoals.isValidGrams(fat)
        ? (carbs: carbs!, protein: protein!, fat: fat!)
        : null;
    return (inGrams: config.macroGramGoals != null, grams: stored);
  }

  /// #642: stores absolute macro goals in grams and switches to them. Under
  /// the lock for the reason given at [setMacroGoals].
  Future<void> setMacroGramGoals(
    double carbGrams,
    double proteinGrams,
    double fatGrams,
  ) async {
    await withTrackedDayLockOnProfile(
      () => _addConfigUsecase.setConfigMacroGoalGrams(
        carbGrams,
        proteinGrams,
        fatGrams,
      ),
    );
  }

  /// Today's calorie goal before activities: what gram goals are compared
  /// against, and what they start from on the first switch (#642).
  Future<double> getKcalGoalWithoutActivities() =>
      _getKcalGoalUsecase.getKcalGoal(totalKcalActivitiesParam: 0);

  // #150: per-meal kcal share configuration
  Future<Map<String, int>> getMealKcalSharesPct() async {
    final config = await _getConfigUsecase.getConfig();
    return config.mealKcalSharesPct;
  }

  Future<void> setMealKcalSharesPct(Map<String, int> shares) async {
    await _addConfigUsecase.setConfigMealKcalSharesPct(shares);
  }

  // #749: calorie targets of chosen weekdays
  Future<Map<int, int>> getWeekdayKcalTargets() async {
    final config = await _getConfigUsecase.getConfig();
    return config.weekdayKcalTargets;
  }

  /// Stores the calorie targets of chosen weekdays and brings the days that
  /// already have a row in line with them, from today on.
  ///
  /// When a row cannot be written, the previous targets come back before the
  /// error is passed on. The caller reports a failed save, and a retry then
  /// still sees which weekdays had a target.
  Future<void> setWeekdayKcalTargets(Map<int, int> targets) =>
      withTrackedDayLockOnProfile(() async {
        final previous = await getWeekdayKcalTargets();
        try {
          await _addConfigUsecase.setConfigWeekdayKcalTargets(targets);
          await updateDaysWithWeekdayTargets(previous);
        } catch (_) {
          try {
            await _addConfigUsecase.setConfigWeekdayKcalTargets(previous);
            await updateDaysWithWeekdayTargets(targets);
          } catch (e, stackTrace) {
            log.warning('Could not undo the weekday targets', e, stackTrace);
          }
          rethrow;
        }
      });

  /// Rewrites the stored goals of today and of every later day whose
  /// weekday has a target now or had one in [previous] (#749).
  ///
  /// A later day has a row once something is logged on it ahead of time,
  /// with the goal it had then. Past days keep theirs, and so do weekdays
  /// that use the normal goal before and after. No row is created.
  Future<void> updateDaysWithWeekdayTargets(Map<int, int> previous) =>
      withTrackedDayLockOnProfile(() async {
        final current = await getWeekdayKcalTargets();
        if (previous.isEmpty && current.isEmpty) return;
        // Rows are labelled in UTC or in local time, depending on what logged
        // them first, so only the calendar date can be compared.
        DateTime dateOf(DateTime day) =>
            DateTime.utc(day.year, day.month, day.day);
        final today = dateOf(await getCurrentLogicalDay());
        final rows = await _getTrackedDayUsecase.getTrackedDaysByRange(
          today.subtract(const Duration(days: 2)),
          DateTime.utc(9999),
        );
        for (final row in rows) {
          final day = dateOf(row.day);
          if (day.isBefore(today) ||
              !(previous.containsKey(day.weekday) ||
                  current.containsKey(day.weekday))) {
            continue;
          }
          await updateTrackedDay(day);
        }
      });

  // #1562: the meals next to the four usual ones
  Future<List<String>> getExtraMeals() async {
    final config = await _getConfigUsecase.getConfig();
    return config.extraMeals;
  }

  Future<void> setExtraMeals(List<String> names) =>
      _addConfigUsecase.setConfigExtraMeals(names);

  /// The day a goal edit means by "today": the logical day under the
  /// configured "Day starts at" boundary (#139), the one Home and the
  /// Diary show, and the one an entry logged now is filed under. On a
  /// 22:00 boundary at 20:40 that is yesterday's date; `DateTime.now()`
  /// would put the goal on a day the user is not looking at (#1360).
  ///
  /// Resolve it once per save and pass the result to every call that
  /// follows, so the row check, its creation and the per-nutrient writes
  /// cannot land on two different days if the boundary passes mid-save.
  Future<DateTime> getCurrentLogicalDay() async {
    final config = await _getConfigUsecase.getConfig();
    return DayBoundaryCalc.currentLogicalDayMinutes(
      config.dayStartOffsetTotalMinutes,
    );
  }

  /// The nutrient goals the user has saved, keyed by [NutrientGoalKeys]
  /// (#1316). Null when they never saved any on this profile; empty when
  /// they cleared them.
  Future<Map<String, double>?> getUserNutrientGoals() async {
    final config = await _getConfigUsecase.getConfig();
    return config.userNutrientGoals;
  }

  /// The goals the Nutrient goals screen opens at on [day], and saves back
  /// where the user leaves them alone (#1316).
  ///
  /// Once goals have been saved these are the stored ones only. [day]'s own
  /// row may have been created earlier, with goals the user has changed or
  /// cleared since, and saving those would bring them back.
  ///
  /// Builds before #1316 kept goals only on the day they were set on. A
  /// profile that has not saved any since gets those of the latest day, up
  /// to [day], that has one, so a single Save carries them over.
  Future<Map<String, double>> getNutrientGoalsToEdit(DateTime day) async {
    final stored = await getUserNutrientGoals();
    if (stored != null) return stored;

    // Compared as calendar dates, not moments: a day created from the Diary
    // holds a UTC midnight, which west of UTC falls on the evening before,
    // so tomorrow's would count as today.
    DateTime dateOf(DateTime d) => DateTime.utc(d.year, d.month, d.day);
    final days = await _getTrackedDayUsecase.getTrackedDaysByRange(
      DateTime(0),
      DateTime(day.year, day.month, day.day, 23, 59, 59, 999),
    );
    days
      ..removeWhere((d) => dateOf(d.day).isAfter(dateOf(day)))
      ..sort((a, b) => dateOf(b.day).compareTo(dateOf(a.day)));
    for (final trackedDay in days) {
      final goals = trackedDay.nutrientGoals;
      if (goals.isNotEmpty) return goals;
    }
    return const {};
  }

  /// Puts the stored nutrient goals on [day]'s row, as [updateTrackedDay]
  /// does with the kcal and macro goals (#1316). For after an import, which
  /// can restore goals that a row already on the device does not have.
  /// Leaves the row alone when no goals were ever saved.
  Future<void> applyUserNutrientGoals(DateTime day) =>
      withTrackedDayLockOnProfile(() async {
        final goals = await getUserNutrientGoals();
        if (goals == null) return;
        await _addTrackedDayUsecase.updateDayNutrientGoals(
          day,
          fibreGoal: goals[NutrientGoalKeys.fibre],
          satFatGoal: goals[NutrientGoalKeys.satFat],
          sugarsGoal: goals[NutrientGoalKeys.sugars],
          sodiumGoal: goals[NutrientGoalKeys.sodium],
          calciumGoal: goals[NutrientGoalKeys.calcium],
          ironGoal: goals[NutrientGoalKeys.iron],
          potassiumGoal: goals[NutrientGoalKeys.potassium],
          vitaminDGoal: goals[NutrientGoalKeys.vitaminD],
          vitaminB12Goal: goals[NutrientGoalKeys.vitaminB12],
          magnesiumGoal: goals[NutrientGoalKeys.magnesium],
          clearAll: true,
        );
      });

  /// #173 (+follow-up): persist user-set per-nutrient goals to today's
  /// tracked-day row. Must be called after ensuring the row exists (the
  /// macro updateTrackedDay flow takes care of creating it). Accepts
  /// the original three nutrients plus the seven from the follow-up.
  ///
  /// #1316: also stores them as the profile's nutrient goals, which every
  /// tracked day created afterwards starts with. With [clearAll] they
  /// replace the stored goals, so a nutrient left null goes back to its
  /// default; without it, only the non-null ones are changed. Days that
  /// already exist, other than [day], keep the goals they have.
  Future<void> setTodayNutrientGoals(
    DateTime day, {
    double? fibreGoal,
    double? satFatGoal,
    double? sugarsGoal,
    double? sodiumGoal,
    double? calciumGoal,
    double? ironGoal,
    double? potassiumGoal,
    double? vitaminDGoal,
    double? vitaminB12Goal,
    double? magnesiumGoal,
    bool clearAll = false,
  }) async {
    final entered = {
      NutrientGoalKeys.fibre: fibreGoal,
      NutrientGoalKeys.satFat: satFatGoal,
      NutrientGoalKeys.sugars: sugarsGoal,
      NutrientGoalKeys.sodium: sodiumGoal,
      NutrientGoalKeys.calcium: calciumGoal,
      NutrientGoalKeys.iron: ironGoal,
      NutrientGoalKeys.potassium: potassiumGoal,
      NutrientGoalKeys.vitaminD: vitaminDGoal,
      NutrientGoalKeys.vitaminB12: vitaminB12Goal,
      NutrientGoalKeys.magnesium: magnesiumGoal,
    };
    // Under the same lock and profile check as the row, so a profile
    // switch cannot put the goals on one profile and the row on another.
    await withTrackedDayLockOnProfile(() async {
      final goals = {
        if (!clearAll) ...?await getUserNutrientGoals(),
        for (final MapEntry(:key, :value) in entered.entries) key: ?value,
      };
      await _addConfigUsecase.setConfigUserNutrientGoals(
        NutrientGoalKeys.sanitise(goals),
      );
      await _addTrackedDayUsecase.updateDayNutrientGoals(
        day,
        fibreGoal: fibreGoal,
        satFatGoal: satFatGoal,
        sugarsGoal: sugarsGoal,
        sodiumGoal: sodiumGoal,
        calciumGoal: calciumGoal,
        ironGoal: ironGoal,
        potassiumGoal: potassiumGoal,
        vitaminDGoal: vitaminDGoal,
        vitaminB12Goal: vitaminB12Goal,
        magnesiumGoal: magnesiumGoal,
        clearAll: clearAll,
      );
    });
  }

  Future<void> updateTrackedDay(DateTime day) =>
      // The goal counts the day's activities, so it is read and written
      // with no boundary move between (#1317).
      withTrackedDayLockOnProfile(() async {
        final totalKcalGoal = await _getKcalGoalUsecase.getKcalGoal(day: day);
        final totalCarbsGoal = await _getMacroGoalUsecase.getCarbsGoal(
          totalKcalGoal,
        );
        final totalFatGoal = await _getMacroGoalUsecase.getFatsGoal(
          totalKcalGoal,
        );
        final totalProteinGoal = await _getMacroGoalUsecase.getProteinsGoal(
          totalKcalGoal,
        );

        final hasTrackedDay = await _addTrackedDayUsecase.hasTrackedDay(day);

        if (hasTrackedDay) {
          await _addTrackedDayUsecase.updateDayCalorieGoal(day, totalKcalGoal);
          await _addTrackedDayUsecase.updateDayMacroGoals(
            day,
            carbsGoal: totalCarbsGoal,
            fatGoal: totalFatGoal,
            proteinGoal: totalProteinGoal,
          );
        } else {
          // No diary entry yet for this day (e.g. first thing in the
          // morning, or right after onboarding). Create the row from the
          // current goals, as callers rely on: without it, follow-up
          // writes like setTodayNutrientGoals find no row and are
          // silently skipped (#1348). Same creation pattern as
          // MealDetailBloc/ActivityDetailBloc.
          await _addTrackedDayUsecase.addNewTrackedDay(
            day,
            totalKcalGoal,
            totalCarbsGoal,
            totalFatGoal,
            totalProteinGoal,
          );
        }
      });
}

enum SystemDropDownType { metric, imperial }
