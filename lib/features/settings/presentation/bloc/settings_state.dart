part of 'settings_bloc.dart';

abstract class SettingsState extends Equatable {
  const SettingsState();
}

class SettingsInitial extends SettingsState {
  @override
  List<Object> get props => [];
}

class SettingsLoadingState extends SettingsState {
  @override
  List<Object?> get props => [];
}

/// The settings could not be read. Nothing from an earlier load is kept.
class SettingsFailedState extends SettingsState {
  @override
  List<Object?> get props => [];
}

class SettingsLoadedState extends SettingsState {
  final String versionNumber;
  final bool sendAnonymousData;
  final AppThemeEntity appTheme;
  final bool usesImperialUnits;
  final bool usesImperialFoodUnits;
  final bool usesImperialHeightUnits;
  final BodyWeightUnit bodyWeightUnit;
  final bool showActivityTracking;
  final bool showMealMacros;
  final bool showBmiCard;
  final bool showEnergyAndMacros; // #1312
  final bool showMealKcalTargets; // #1642
  final bool notificationsEnabled;
  final int notificationHour;
  final int notificationMinute;
  final bool reminderSkipsLoggedDays; // #538
  final String? selectedLocale;
  final int offCacheCount;
  final int offCacheSizeBytes;
  final bool showMicronutrients; // #237
  final EnergyUnit energyUnit; // #177, #1716
  final int dayStartOffsetHours; // #139
  final int dayStartOffsetMinutes; // #139 follow-up
  final bool useMaterialYou; // #415
  final int? accentColor; // #415 follow-up
  /// True while the active profile holds Try Demo / dev sample data.
  /// Privacy settings lock Sentry opt-in for that session.
  final bool isDemoData;

  /// Whether workouts are imported from Health Connect / Apple Health, and
  /// the share of their reported energy that is credited. The multiplier is
  /// null until the user first opts in.
  final bool healthImportEnabled;
  final double? healthWorkoutKcalMultiplier;

  /// #1126: whether the meal-detail unit dropdown defaults to weight/volume
  /// even when the food has a scalable serving. False = pre-existing
  /// behaviour.
  final bool defaultToRawFoodUnits;

  /// #1304: whether the active profile's custom trackers are shown.
  final bool customTrackersEnabled;

  /// #533: whether the active profile's streak uses rest days.
  final bool streakRestDays;

  /// #1311: the equation the calorie goal is calculated with.
  final EnergyEquationEntity energyEquation;

  const SettingsLoadedState(
    this.versionNumber,
    this.sendAnonymousData,
    this.appTheme,
    this.usesImperialUnits, {
    this.usesImperialFoodUnits = false,
    this.usesImperialHeightUnits = false,
    this.bodyWeightUnit = BodyWeightUnit.kg,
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
    this.offCacheCount = 0,
    this.offCacheSizeBytes = 0,
    this.showMicronutrients = false,
    this.energyUnit = EnergyUnit.kcal,
    this.dayStartOffsetHours = 0,
    this.dayStartOffsetMinutes = 0,
    this.useMaterialYou = true,
    this.accentColor,
    this.isDemoData = false,
    this.healthImportEnabled = false,
    this.healthWorkoutKcalMultiplier,
    this.defaultToRawFoodUnits = false,
    this.customTrackersEnabled = false,
    this.streakRestDays = false,
    this.energyEquation = EnergyEquationEntity.defaultEquation,
  });

  @override
  List<Object?> get props => [
        versionNumber,
        sendAnonymousData,
        appTheme,
        usesImperialUnits,
        usesImperialFoodUnits,
        usesImperialHeightUnits,
        bodyWeightUnit,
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
        offCacheCount,
        offCacheSizeBytes,
        showMicronutrients,
        energyUnit,
        dayStartOffsetHours,
        dayStartOffsetMinutes,
        useMaterialYou,
        accentColor,
        isDemoData,
        healthImportEnabled,
        healthWorkoutKcalMultiplier,
        defaultToRawFoodUnits,
        customTrackersEnabled,
        streakRestDays,
        energyEquation,
      ];
}
