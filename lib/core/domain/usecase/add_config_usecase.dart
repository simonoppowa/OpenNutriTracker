import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/domain/entity/trends_chart.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';

class AddConfigUsecase {
  final ConfigRepository _configRepository;

  AddConfigUsecase(this._configRepository);

  Future<void> addConfig(ConfigEntity configEntity) async {
    await _configRepository.updateConfig(configEntity);
  }

  Future<void> setConfigDisclaimer(bool hasAcceptedDisclaimer) async {
    await _configRepository.setConfigDisclaimer(hasAcceptedDisclaimer);
  }

  Future<void> setConfigHasAcceptedAnonymousData(
    bool hasAcceptedAnonymousData,
  ) async {
    await _configRepository.setConfigHasAcceptedAnonymousData(
      hasAcceptedAnonymousData,
    );
  }

  Future<void> setConfigHasAcceptedPolicy(bool hasAcceptedPolicy) async {
    await _configRepository.setConfigHasAcceptedPolicy(hasAcceptedPolicy);
  }

  Future<void> setConfigPolicyNoticeRevisionSeen(int revision) async {
    await _configRepository.setConfigPolicyNoticeRevisionSeen(revision);
  }

  Future<void> setConfigAppTheme(AppThemeEntity appTheme) async {
    await _configRepository.setConfigAppTheme(appTheme);
  }

  Future<void> setConfigUsesImperialUnits(bool usesImperialUnits) async {
    await _configRepository.setConfigUsesImperialUnits(usesImperialUnits);
  }

  Future<void> setConfigUsesImperialFoodUnits(bool usesImperial) async {
    await _configRepository.setConfigUsesImperialFoodUnits(usesImperial);
  }

  Future<void> setConfigUsesImperialHeightUnits(bool usesImperial) async {
    await _configRepository.setConfigUsesImperialHeightUnits(usesImperial);
  }

  Future<void> setConfigBodyWeightUnit(BodyWeightUnit unit) async {
    await _configRepository.setConfigBodyWeightUnit(unit);
  }

  Future<void> setConfigKcalAdjustment(double kcalAdjustment) async {
    await _configRepository.setConfigKcalAdjustment(kcalAdjustment);
  }

  /// Null clears the fixed goal, so the calculated goal applies again.
  Future<void> setConfigFixedKcalGoal(double? kcal) async {
    await _configRepository.setConfigFixedKcalGoal(kcal);
  }

  Future<void> setConfigEnergyEquation(EnergyEquationEntity equation) async {
    await _configRepository.setConfigEnergyEquation(equation);
  }

  Future<void> setConfigMacroGoalPct(
    double carbGoalPct,
    double proteinGoalPct,
    double fatPctGoal,
  ) async {
    await _configRepository.setUserMacroPct(
      carbGoalPct,
      proteinGoalPct,
      fatPctGoal,
    );
  }

  /// #642: absolute macro goals in grams; switches to them.
  Future<void> setConfigMacroGoalGrams(
    double carbGrams,
    double proteinGrams,
    double fatGrams,
  ) async {
    await _configRepository.setUserMacroGrams(
      carbGrams,
      proteinGrams,
      fatGrams,
    );
  }

  Future<void> setConfigMacroGoalsInGrams(bool inGrams) async {
    await _configRepository.setUserMacroGoalsInGrams(inGrams);
  }

  Future<void> setConfigShowActivityTracking(bool show) async {
    await _configRepository.setConfigShowActivityTracking(show);
  }

  Future<void> setConfigShareRecentFoods(bool value) async {
    await _configRepository.setConfigShareRecentFoods(value);
  }

  Future<void> setConfigShowMealMacros(bool show) async {
    await _configRepository.setConfigShowMealMacros(show);
  }

  Future<void> setConfigShowBmiCard(bool show) async {
    await _configRepository.setConfigShowBmiCard(show);
  }

  Future<void> setConfigShowEnergyAndMacros(bool show) async {
    await _configRepository.setConfigShowEnergyAndMacros(show);
  }

  Future<void> setConfigShowMealKcalTargets(bool show) async {
    await _configRepository.setConfigShowMealKcalTargets(show);
  }

  Future<void> setSelectedLocale(String? locale) async {
    await _configRepository.setSelectedLocale(locale);
  }

  Future<void> setConfigShowMicronutrients(bool show) async {
    await _configRepository.setConfigShowMicronutrients(show);
  }

  Future<void> setConfigEnergyUnit(EnergyUnit energyUnit) async {
    await _configRepository.setConfigEnergyUnit(energyUnit);
  }

  Future<void> setConfigDefaultToRawFoodUnits(bool value) async {
    await _configRepository.setConfigDefaultToRawFoodUnits(value);
  }

  Future<void> setConfigCompactLayout(bool value) async {
    await _configRepository.setConfigCompactLayout(value);
  }

  Future<void> setConfigMealKcalSharesPct(Map<String, int> shares) async {
    await _configRepository.setConfigMealKcalSharesPct(shares);
  }

  Future<void> setConfigWeekdayKcalTargets(Map<int, int> targets) async {
    await _configRepository.setConfigWeekdayKcalTargets(targets);
  }

  Future<void> setConfigBodyFatTargetPercent(double? percent) =>
      _configRepository.setConfigBodyFatTargetPercent(percent);

  Future<void> setConfigExtraMeals(List<String> names) =>
      _configRepository.setConfigExtraMeals(names);

  Future<void> setDiarySortPreference(String mealKey, int sortIndex) async {
    await _configRepository.setDiarySortPreference(mealKey, sortIndex);
  }

  Future<void> setConfigNutrientPanelVisibility(
    Map<String, bool> visibility,
  ) async {
    await _configRepository.setConfigNutrientPanelVisibility(visibility);
  }

  Future<void> setConfigTrendsChartOrder(List<TrendsChart> order) async {
    await _configRepository.setConfigTrendsChartOrder(order);
  }

  Future<void> setConfigDailyWaterGoalMl(int goalMl) async {
    await _configRepository.setConfigDailyWaterGoalMl(goalMl);
  }

  Future<void> setConfigUserNutrientGoals(Map<String, double> goals) async {
    await _configRepository.setConfigUserNutrientGoals(goals);
  }

  Future<void> setConfigUseMaterialYou(bool useMaterialYou) async {
    await _configRepository.setConfigUseMaterialYou(useMaterialYou);
  }

  Future<void> setConfigAccentColor(int? value) async {
    await _configRepository.setConfigAccentColor(value);
  }

  Future<void> setConfigFoodSourceToggles(Map<String, bool> toggles) async {
    await _configRepository.setConfigFoodSourceToggles(toggles);
  }

  Future<void> setConfigIsDemoData(bool isDemoData) async {
    await _configRepository.setIsDemoData(isDemoData);
  }

  Future<void> setConfigCustomTrackersEnabled(bool enabled) async {
    await _configRepository.setConfigCustomTrackersEnabled(enabled);
  }

  Future<void> setConfigHealthImportEnabled(bool enabled) async {
    await _configRepository.setConfigHealthImportEnabled(enabled);
  }

  Future<void> setConfigHealthWorkoutKcalMultiplier(double multiplier) async {
    await _configRepository.setConfigHealthWorkoutKcalMultiplier(multiplier);
  }

  Future<void> setConfigHealthExportEnabled(bool enabled) async {
    await _configRepository.setConfigHealthExportEnabled(enabled);
  }
}
