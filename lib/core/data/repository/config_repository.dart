import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/app_theme_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/domain/entity/kcal_schedule_entity.dart';
import 'package:opennutritracker/core/domain/entity/trends_chart.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';

class ConfigRepository {
  final ConfigDataSource _configDataSource;

  ConfigRepository(this._configDataSource);

  Future<void> updateConfig(ConfigEntity configEntity) async {
    final configDBO = ConfigDBO.fromConfigEntity(configEntity);
    await _configDataSource.addConfig(configDBO);
  }

  Future<void> setConfigDisclaimer(bool hasAcceptedDisclaimer) async {
    await _configDataSource.setConfigDisclaimer(hasAcceptedDisclaimer);
  }

  Future<void> setConfigHasAcceptedAnonymousData(
    bool hasAcceptedAnonymousData,
  ) async {
    await _configDataSource.setConfigAcceptedAnonymousData(
      hasAcceptedAnonymousData,
    );
  }

  Future<void> setConfigHasAcceptedPolicy(bool hasAcceptedPolicy) async {
    await _configDataSource.setConfigAcceptedPolicy(hasAcceptedPolicy);
  }

  Future<void> setConfigPolicyNoticeRevisionSeen(int revision) async {
    await _configDataSource.setConfigPolicyNoticeRevisionSeen(revision);
  }

  Future<bool> getConfigHasAcceptedAnonymousData() async {
    return await _configDataSource.getHasAcceptedAnonymousData();
  }

  Future<AppThemeEntity> getConfigAppTheme() async {
    final appThemeDBO = await _configDataSource.getAppTheme();
    return AppThemeEntity.fromAppThemeDBO(appThemeDBO);
  }

  Future<void> setConfigAppTheme(AppThemeEntity appTheme) async {
    await _configDataSource.setConfigAppTheme(
      AppThemeDBO.fromAppThemeEntity(appTheme),
    );
  }

  Future<ConfigEntity> getConfig() async {
    final configDBO = await _configDataSource.getConfig();
    return ConfigEntity.fromConfigDBO(configDBO);
  }

  Future<ConfigDBO> getConfigDBO() async {
    final configDBO = await _configDataSource.getConfig();
    return configDBO;
  }

  Future<void> setConfigUsesImperialUnits(bool usesImperialUnits) async {
    await _configDataSource.setConfigUsesImperialUnits(usesImperialUnits);
  }

  Future<void> setConfigUsesImperialFoodUnits(bool usesImperial) async {
    await _configDataSource.setConfigUsesImperialFoodUnits(usesImperial);
  }

  Future<void> setConfigUsesImperialHeightUnits(bool usesImperial) async {
    await _configDataSource.setConfigUsesImperialHeightUnits(usesImperial);
  }

  Future<void> setConfigBodyWeightUnit(BodyWeightUnit unit) async {
    await _configDataSource.setConfigBodyWeightUnitIndex(unit.index);
  }

  Future<double> getConfigKcalAdjustment() async {
    return await _configDataSource.getKcalAdjustment();
  }

  Future<void> setConfigKcalAdjustment(double kcalAdjustment) async {
    await _configDataSource.setConfigKcalAdjustment(kcalAdjustment);
  }

  Future<void> setConfigFixedKcalGoal(double? kcal) async {
    await _configDataSource.setConfigFixedKcalGoal(kcal);
  }

  Future<void> setConfigEnergyEquation(EnergyEquationEntity equation) async {
    await _configDataSource.setConfigEnergyEquation(equation.key);
  }

  Future<void> setConfigShowActivityTracking(bool show) async {
    await _configDataSource.setConfigShowActivityTracking(show);
  }

  Future<void> setConfigShareRecentFoods(bool value) async {
    await _configDataSource.setConfigShareRecentFoods(value);
  }

  Future<void> setConfigShowMealMacros(bool show) async {
    await _configDataSource.setConfigShowMealMacros(show);
  }

  Future<void> setConfigShowBmiCard(bool show) async {
    await _configDataSource.setConfigShowBmiCard(show);
  }

  Future<void> setConfigShowEnergyAndMacros(bool show) async {
    await _configDataSource.setConfigShowEnergyAndMacros(show);
  }

  Future<void> setConfigShowMealKcalTargets(bool show) async {
    await _configDataSource.setConfigShowMealKcalTargets(show);
  }

  Future<void> setUserMacroPct(double carbs, double protein, double fat) async {
    await _configDataSource.setConfigCarbGoalPct(carbs);
    await _configDataSource.setConfigProteinGoalPct(protein);
    await _configDataSource.setConfigFatGoalPct(fat);
  }

  Future<void> setUserMacroGrams(
    double carbs,
    double protein,
    double fat,
  ) async {
    await _configDataSource.setConfigMacroGoalGrams(carbs, protein, fat);
  }

  Future<void> setUserMacroGoalsInGrams(bool inGrams) async {
    await _configDataSource.setConfigMacroGoalsInGrams(inGrams);
  }

  Future<void> setConfigGoalSettings({
    required double? kcalAdjustment,
    required double? fixedKcalGoal,
    required EnergyEquationEntity? energyEquation,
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
    required bool? weekdayKcalTargetsPaused,
    required Map<String, int?>? dateKcalTargets,
  }) async {
    await _configDataSource.setConfigGoalSettings(
      kcalAdjustment: kcalAdjustment,
      fixedKcalGoal: fixedKcalGoal,
      energyEquation: energyEquation?.key,
      carbGoalPct: carbGoalPct,
      proteinGoalPct: proteinGoalPct,
      fatGoalPct: fatGoalPct,
      mealKcalSharesPct: mealKcalSharesPct,
      dailyWaterGoalMl: dailyWaterGoalMl,
      macroGoalsInGrams: macroGoalsInGrams,
      carbGoalGrams: carbGoalGrams,
      proteinGoalGrams: proteinGoalGrams,
      fatGoalGrams: fatGoalGrams,
      nutrientGoals: nutrientGoals,
      weekdayKcalTargets: weekdayKcalTargets,
      weekdayKcalTargetsPaused: weekdayKcalTargetsPaused,
      dateKcalTargets: dateKcalTargets,
    );
  }

  Future<void> setConfigKcalSchedule(KcalScheduleEntity schedule) async {
    await _configDataSource.setConfigWeekdayKcalTargets(
      schedule.weekdayTargets,
      dateTargets: schedule.dateTargets,
      paused: schedule.paused,
    );
  }

  Future<void> setNotificationsEnabled(bool enabled) async {
    await _configDataSource.setNotificationsEnabled(enabled);
  }

  Future<void> setNotificationTime(int hour, int minute) async {
    await _configDataSource.setNotificationTime(hour, minute);
  }

  Future<void> setReminderSkipsLoggedDays(bool skips) async {
    await _configDataSource.setReminderSkipsLoggedDays(skips);
  }

  Future<String?> getSelectedLocale() async {
    return await _configDataSource.getSelectedLocale();
  }

  Future<void> setSelectedLocale(String? locale) async {
    await _configDataSource.setSelectedLocale(locale);
  }

  Future<bool> getLocaleSyncSeeded() async {
    return await _configDataSource.getLocaleSyncSeeded();
  }

  Future<void> setLocaleSyncSeeded() async {
    await _configDataSource.setLocaleSyncSeeded();
  }

  Future<void> clearLocaleSyncSeeded() async {
    await _configDataSource.clearLocaleSyncSeeded();
  }

  Future<bool> getHasLeftTip() => _configDataSource.getHasLeftTip();

  Future<void> setHasLeftTip() => _configDataSource.setHasLeftTip();

  Future<void> setConfigShowMicronutrients(bool show) async {
    await _configDataSource.setConfigShowMicronutrients(show);
  }

  Future<void> setConfigEnergyUnit(EnergyUnit energyUnit) async {
    await _configDataSource.setConfigEnergyUnit(energyUnit);
  }

  Future<void> setConfigDefaultToRawFoodUnits(bool value) async {
    await _configDataSource.setConfigDefaultToRawFoodUnits(value);
  }

  Future<void> setConfigCompactLayout(bool value) async {
    await _configDataSource.setConfigCompactLayout(value);
  }

  Future<void> setConfigMealKcalSharesPct(Map<String, int> shares) async {
    await _configDataSource.setConfigMealKcalSharesPct(shares);
  }

  Future<void> setConfigExtraMeals(List<String> names) =>
      _configDataSource.setConfigExtraMeals(names);

  Future<void> addConfigExtraMeals(List<String> names) =>
      _configDataSource.addConfigExtraMeals(names);

  Future<String?> getCustomMealFormMode() async {
    return await _configDataSource.getCustomMealFormMode();
  }

  Future<void> setCustomMealFormMode(String mode) async {
    await _configDataSource.setCustomMealFormMode(mode);
  }

  Future<Map<String, int>?> getDiarySortPreferences() async {
    return await _configDataSource.getDiarySortPreferences();
  }

  Future<void> setDiarySortPreference(String mealKey, int sortIndex) async {
    await _configDataSource.setDiarySortPreference(mealKey, sortIndex);
  }

  Future<void> setConfigNutrientPanelVisibility(
    Map<String, bool> visibility,
  ) async {
    await _configDataSource.setConfigNutrientPanelVisibility(visibility);
  }

  Future<void> setConfigTrendsChartOrder(List<TrendsChart> order) async {
    await _configDataSource.setConfigTrendsChartOrder([
      for (final chart in order) chart.name,
    ]);
  }

  Future<void> setConfigDailyWaterGoalMl(int goalMl) async {
    await _configDataSource.setConfigDailyWaterGoalMl(goalMl);
  }

  Future<void> setConfigUserNutrientGoals(Map<String, double> goals) async {
    await _configDataSource.setConfigUserNutrientGoals(goals);
  }

  Future<void> setFastingWarningAcknowledged(bool acknowledged) async {
    await _configDataSource.setFastingWarningAcknowledged(acknowledged);
  }

  Future<void> setIsDemoData(bool isDemoData) async {
    await _configDataSource.setIsDemoData(isDemoData);
  }

  Future<void> setConfigUseMaterialYou(bool useMaterialYou) async {
    await _configDataSource.setConfigUseMaterialYou(useMaterialYou);
  }

  Future<void> setConfigAccentColor(int? value) async {
    await _configDataSource.setConfigAccentColor(value);
  }

  Future<void> setConfigScannerPortraitLock(bool value) async {
    await _configDataSource.setConfigScannerPortraitLock(value);
  }

  Future<void> setConfigFoodSourceToggles(Map<String, bool> toggles) async {
    await _configDataSource.setConfigFoodSourceToggles(toggles);
  }

  Future<void> setConfigCustomTrackersEnabled(bool enabled) async {
    await _configDataSource.setConfigCustomTrackersEnabled(enabled);
  }

  Future<void> setConfigHealthImportEnabled(bool enabled) async {
    await _configDataSource.setConfigHealthImportEnabled(enabled);
  }

  Future<void> setConfigHealthWorkoutKcalMultiplier(double multiplier) async {
    await _configDataSource.setConfigHealthWorkoutKcalMultiplier(multiplier);
  }

  Future<void> setConfigHealthLastImportAt(DateTime? importedAt) async {
    await _configDataSource.setConfigHealthLastImportAt(importedAt);
  }

  Future<void> setConfigHealthExportEnabled(bool enabled) async {
    await _configDataSource.setConfigHealthExportEnabled(enabled);
  }

  Future<void> setConfigHealthLastExportAt(DateTime? exportedAt) async {
    await _configDataSource.setConfigHealthLastExportAt(exportedAt);
  }

  Future<void> setConfigHealthExportedDay(
    String day,
    String? fingerprint,
  ) async {
    await _configDataSource.setConfigHealthExportedDay(day, fingerprint);
  }

  Future<void> setConfigHealthExportedDays(
    Map<String, String> fingerprints,
  ) async {
    await _configDataSource.setConfigHealthExportedDays(fingerprints);
  }

  Future<void> addConfigHealthDeletedWorkout(
    String externalId,
    DateTime startedAt,
  ) async {
    await _configDataSource.addConfigHealthDeletedWorkout(
      externalId,
      startedAt,
    );
  }

  Future<void> mergeConfigHealthDeletedWorkouts(
    Map<String, DateTime> restored,
  ) async {
    await _configDataSource.mergeConfigHealthDeletedWorkouts(restored);
  }

  Future<void> pruneConfigHealthDeletedWorkouts(DateTime cutoff) async {
    await _configDataSource.pruneConfigHealthDeletedWorkouts(cutoff);
  }
}
