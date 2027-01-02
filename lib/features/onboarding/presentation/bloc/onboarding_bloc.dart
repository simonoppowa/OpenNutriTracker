import 'dart:io';
import 'dart:ui' show Locale;

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/kcal_goal_breakdown_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/locale_units.dart';
import 'package:opennutritracker/core/utils/off_const.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/core/utils/url_const.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/onboarding_targets_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_data_mask_entity.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';

part 'onboarding_event.dart';

part 'onboarding_state.dart';

class OnboardingBloc extends Bloc<OnboardingEvent, OnboardingState> {
  /// Answers collected so far. Not final: the bloc is a singleton, so a
  /// second trip through onboarding has to start from a clean sheet rather
  /// than the previous run's data. See [resetSelection].
  UserDataMaskEntity userSelection = UserDataMaskEntity();

  /// Whether the daily reminder was already on when onboarding started, so
  /// that finishing asks for the notification permission only for a reminder
  /// that is being switched on.
  bool dailyReminderWasEnabled = false;
  final AddUserUsecase _addUserUsecase;
  final AddConfigUsecase _addConfigUsecase;
  final GetConfigUsecase _getConfigUsecase;
  final AddWeightLogUsecase _addWeightLogUsecase;
  final GetWeightLogUsecase? _getWeightLogUsecase;
  final DailyReminderScheduler _reminderScheduler;
  final GetProfilesUsecase? _getProfilesUsecase;
  final String? _localeName;
  final _log = Logger('OnboardingBloc');

  OnboardingBloc(
    this._addUserUsecase,
    this._addConfigUsecase,
    this._getConfigUsecase,
    this._addWeightLogUsecase,
    this._reminderScheduler, {
    GetProfilesUsecase? getProfilesUsecase,
    GetWeightLogUsecase? getWeightLogUsecase,
    @visibleForTesting String? localeName,
  }) : _getProfilesUsecase = getProfilesUsecase,
       _getWeightLogUsecase = getWeightLogUsecase,
       _localeName = localeName,
       super(OnboardingInitialState()) {
    on<LoadOnboardingEvent>((event, emit) async {
      emit(OnboardingLoadingState());
      await _seedUnitSelection();
      await _seedFoodSourceSelection();
      await _seedAppearanceSelection();
      await _seedDailyReminderSelection();
      emit(OnboardingLoadedState());
    });
  }

  /// Drops the answers from a previous run of the flow.
  ///
  /// Onboarding runs again whenever a profile is added, and this bloc is a
  /// lazy singleton, so without this the second run opens prefilled with the
  /// first profile's gender, birthday, height and weight.
  ///
  /// Called synchronously as the screen initialises, before the first build,
  /// so no page can render another profile's data even for one frame.
  void resetSelection() {
    userSelection = UserDataMaskEntity();
  }

  /// Whether a profile is being added next to others, rather than the app
  /// being set up for the first time. The settings they share are then in use
  /// as they are, even one that nobody ever chose. The profile being set up is
  /// already in the list. Without a [GetProfilesUsecase] it counts as alone.
  bool get _otherProfilesExist =>
      (_getProfilesUsecase?.getProfiles().length ?? 1) > 1;

  /// Picks the unit toggles the height/weight page opens on.
  ///
  /// A stored preference always wins. Units live in the shared app config,
  /// so by the time someone adds a second profile they have already chosen
  /// once. Re-guessing would override that choice, and because finishing
  /// onboarding writes the units back to the shared box, it would change the
  /// first profile's units too.
  ///
  /// Only a genuine first run falls through to the locale. The profile count
  /// decides that together with the stored preference, because a metric choice
  /// from before the units were split reads as if none had been made.
  Future<void> _seedUnitSelection() async {
    if (_otherProfilesExist ||
        await _getConfigUsecase.hasExplicitUnitPreferences()) {
      final config = await _getConfigUsecase.getConfig();
      userSelection.heightUsesImperial = config.usesImperialHeightUnits;
      userSelection.bodyWeightUnit = config.bodyWeightUnit;
      userSelection.foodUsesImperial = config.usesImperialFoodUnits;
      return;
    }

    final defaults = LocaleUnitDefaults.fromLocale(
      _localeName ?? Platform.localeName,
    );
    userSelection.heightUsesImperial = defaults.heightUsesImperial;
    userSelection.bodyWeightUnit = defaults.bodyWeightUnit;
    userSelection.foodUsesImperial = defaults.foodUsesImperial;
  }

  /// Picks which food databases the "Other options" page starts with.
  /// Follows the same rule as the units: a stored choice wins, and only a
  /// first run falls back to the locale. With other profiles there, having
  /// stored nothing means every database is on, and that is kept too: the
  /// locale would switch some of them off for everyone.
  /// Open Food Facts' switch (#946) is kept either way.
  Future<void> _seedFoodSourceSelection() async {
    final config = await _getConfigUsecase.getConfig();
    if (_otherProfilesExist ||
        await _getConfigUsecase.hasExplicitFoodSourceToggles()) {
      userSelection.foodSourceToggles = Map<String, bool>.from(
        config.foodSourceToggles,
      );
      return;
    }
    final off = config.foodSourceToggles[OFFConst.offSourceCode];
    userSelection.foodSourceToggles = {
      ...defaultFoodSourceToggles(_localeName ?? Platform.localeName),
      OFFConst.offSourceCode: ?off,
    };
  }

  /// Starts the theme and accent on the stored choices. All profiles share
  /// them and finishing onboarding writes them back, so without this adding a
  /// second profile would drop them. An untouched config reads as the default.
  Future<void> _seedAppearanceSelection() async {
    final config = await _getConfigUsecase.getConfig();
    userSelection.appTheme = config.appTheme;
    userSelection.useMaterialYou = config.useMaterialYou;
    userSelection.accentColor = config.accentColor;
  }

  /// Puts [theme] back to the stored theme and accent. The options page shows
  /// a choice at once, but only finishing onboarding stores it, so every other
  /// way out ends here. A failure is logged: it must not keep the user from
  /// leaving, and the next start reads the stored look anyway.
  Future<void> showStoredAppearance(ThemeModeProvider theme) async {
    try {
      final config = await _getConfigUsecase.getConfig();
      theme
        ..updateTheme(config.appTheme)
        ..updateUseMaterialYou(config.useMaterialYou)
        ..updateAccentColor(config.accentColor);
    } catch (error, stackTrace) {
      _log.warning('Could not show the stored theme again', error, stackTrace);
    }
  }

  /// Starts the daily reminder on the stored setting, for the same reason:
  /// without it, adding a profile would switch the reminder off for everyone
  /// and cancel its alarm.
  Future<void> _seedDailyReminderSelection() async {
    final config = await _getConfigUsecase.getConfig();
    dailyReminderWasEnabled = config.notificationsEnabled;
    userSelection.dailyReminderEnabled = dailyReminderWasEnabled;
  }

  /// The goals already stored for this profile, as a restored backup leaves
  /// them, or null when it has no fixed calorie goal.
  Future<OnboardingTargetsEntity?> getStoredTargets() async {
    final config = await _getConfigUsecase.getConfig();
    final kcal = CalorieGoalCalc.validFixedKcalGoal(config.userFixedKcalGoal);
    if (kcal == null) return null;
    return OnboardingTargetsEntity(
      kcal: kcal,
      macros: MacroGramGoals.effective(
        inGrams: config.userMacroGoalsInGrams,
        carbs: config.userCarbGoalGrams,
        protein: config.userProteinGoalGrams,
        fat: config.userFatGoalGrams,
      ),
    );
  }

  Future<void> _saveTargets(OnboardingTargetsEntity targets) async {
    await _addConfigUsecase.setConfigFixedKcalGoal(targets.kcal);
    final macros = targets.macros;
    if (macros == null) {
      await _addConfigUsecase.setConfigMacroGoalsInGrams(false);
    } else {
      await _addConfigUsecase.setConfigMacroGoalGrams(
        macros.carbs,
        macros.protein,
        macros.fat,
      );
    }
  }

  /// Takes back the targets that a save on the other path left behind when it
  /// failed or the app was closed in the middle of it. Without this they would
  /// replace the calculated goal that the overview has just shown.
  ///
  /// [before] holds the goals to put back in their place, which are those of
  /// a restored backup.
  Future<void> clearStoredTargets({ConfigEntity? before}) async {
    final config = await _getConfigUsecase.getConfig();
    final kcal = before?.userFixedKcalGoal;
    if (config.userFixedKcalGoal != kcal) {
      await _addConfigUsecase.setConfigFixedKcalGoal(kcal);
    }
    final grams = before?.macroGramGoals;
    if (grams != null) {
      await _addConfigUsecase.setConfigMacroGoalGrams(
        grams.carbs,
        grams.protein,
        grams.fat,
      );
    } else if (config.userMacroGoalsInGrams == true) {
      await _addConfigUsecase.setConfigMacroGoalsInGrams(false);
    }
  }

  /// The settings as stored now, for [clearStoredTargets].
  Future<ConfigEntity> getStoredConfig() => _getConfigUsecase.getConfig();

  /// Saves everything the pages asked for. [targets] are the goals of someone
  /// who entered them instead of body data (#1754); [userEntity] then has
  /// none.
  Future<void> saveOnboardingData(
    UserEntity userEntity,
    bool hasAcceptedDataCollection,
    bool heightImperial,
    BodyWeightUnit bodyWeightUnit,
    bool foodImperial, {
    required AppThemeEntity appTheme,
    required Map<String, bool> foodSourceToggles,
    required bool dailyReminderEnabled,
    required Locale reminderLocale,
    required bool useMaterialYou,
    required int? accentColor,
    OnboardingTargetsEntity? targets,
  }) async {
    // Before the user: once there is one, onboarding is over, and a user
    // without body data has no goal but this.
    if (targets != null) await _saveTargets(targets);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // A restored backup can have left a weigh-in for today (#1355).
    final restored = await _weighInOf(today);
    final weightKG = userEntity.weightKG;
    final sameWeight =
        weightKG != null &&
        restored != null &&
        _readsTheSame(restored.weightKg, weightKG, bodyWeightUnit);
    // Kept to the entry's exact weight, so the profile and the log agree.
    if (sameWeight) userEntity.weightKG = restored.weightKg;
    await _addUserUsecase.addUser(userEntity);
    // The weight given here is the first reading, not only the profile's
    // current value: without it Weight history opened empty on a profile
    // that plainly has a weight (#1367). The log holds one entry a day, so
    // this one would replace a restored one: that stays as it is if the
    // weight is the same, and keeps its note if not.
    if (weightKG != null && !sameWeight) {
      await _addWeightLogUsecase.addEntry(
        WeightLogEntity(date: today, weightKg: weightKG, note: restored?.note),
      );
    }
    // Privacy policy is required to leave the intro page, so completing
    // onboarding always means the user accepted it. Persist that – the flag
    // previously only lived in ephemeral intro UI state.
    await _addConfigUsecase.setConfigHasAcceptedPolicy(true);
    // Someone accepting the policy now has read the current revision, so
    // stamp it: the change notice is for users who onboarded against an older
    // one, and telling a brand-new user that the document they just read has
    // changed is the small wrongness that makes the next notice trusted less
    // (#887).
    await _addConfigUsecase.setConfigPolicyNoticeRevisionSeen(
      URLConst.policyRevision,
    );
    await _addConfigUsecase.setConfigHasAcceptedAnonymousData(
      hasAcceptedDataCollection,
    );
    await _addConfigUsecase.setConfigUsesImperialHeightUnits(heightImperial);
    await _addConfigUsecase.setConfigBodyWeightUnit(bodyWeightUnit);
    // Food units are chosen explicitly during onboarding, so someone on feet
    // and stones can still log food in grams.
    await _addConfigUsecase.setConfigUsesImperialFoodUnits(foodImperial);
    // "Other options" page: theme, food databases and the daily reminder.
    // The screen asks for the notification permission before this is
    // called, so dailyReminderEnabled arrives here already downgraded to
    // false when it was denied.
    await _addConfigUsecase.setConfigAppTheme(appTheme);
    if (foodSourceToggles.isNotEmpty) {
      await _addConfigUsecase.setConfigFoodSourceToggles(foodSourceToggles);
    }
    await _setDailyReminder(dailyReminderEnabled, reminderLocale);
    await _addConfigUsecase.setConfigUseMaterialYou(useMaterialYou);
    await _addConfigUsecase.setConfigAccentColor(accentColor);
    // Defensive: real onboarding always starts from a wiped, un-onboarded
    // profile (either fresh install, or the demo-mode banner's own wipe
    // before returning here), so this is normally already false — but
    // clearing it explicitly means a real profile can never be left
    // showing the demo-mode banner by some other, future path into
    // onboarding.
    await _addConfigUsecase.setConfigIsDemoData(false);
  }

  /// The weigh-in filed under [day], the one a new entry for it replaces.
  Future<WeightLogEntity?> _weighInOf(DateTime day) async {
    final entries = await _getWeightLogUsecase?.getAllEntries() ?? const [];
    return entries.where((entry) => entry.filedDay == day).firstOrNull;
  }

  /// Whether the app shows both weights as the same number in [unit]. A
  /// weight shown in pounds or stones and typed in again comes back as a
  /// slightly different number of kilograms.
  static bool _readsTheSame(double aKg, double bKg, BodyWeightUnit unit) {
    String shown(double kg) =>
        formatBodyWeight(kg, unit, kgLabel: '', lbLabel: '', stLabel: '');
    return shown(aKg) == shown(bKg);
  }

  /// Schedules or cancels the reminder and saves the choice, through the
  /// scheduler so that a start-up or language refresh still in flight cannot
  /// cancel the alarm between the two (#1389). It schedules at the saved
  /// time, 8:00 on a first run. A failure is logged and onboarding still
  /// finishes: the scheduler reads the saved flag back and brings the alarm
  /// into line with it, so Settings reads the reminder the way the OS holds
  /// it.
  Future<void> _setDailyReminder(bool enabled, Locale locale) async {
    try {
      await _reminderScheduler.setEnabled(enabled, locale: locale);
    } catch (error, stackTrace) {
      _log.warning('Could not set up the daily reminder', error, stackTrace);
    }
  }

  double? getOverviewCalorieGoal() {
    final userEntity = userSelection.toUserEntity();
    double? calorieGoal;
    if (userEntity != null) {
      calorieGoal = CalorieGoalCalc.getTotalKcalGoal(userEntity, 0);
    }
    return calorieGoal;
  }

  double? getOverviewCarbsGoal() {
    final userEntity = userSelection.toUserEntity();
    final calorieGoal = getOverviewCalorieGoal();
    double? carbsGoal;
    if (userEntity != null && calorieGoal != null) {
      carbsGoal = MacroCalc.getTotalCarbsGoal(calorieGoal);
    }
    return carbsGoal;
  }

  double? getOverviewFatGoal() {
    final userEntity = userSelection.toUserEntity();
    final calorieGoal = getOverviewCalorieGoal();
    double? fatGoal;
    if (userEntity != null && calorieGoal != null) {
      fatGoal = MacroCalc.getTotalFatsGoal(calorieGoal);
    }
    return fatGoal;
  }

  double? getOverviewProteinGoal() {
    final userEntity = userSelection.toUserEntity();
    final calorieGoal = getOverviewCalorieGoal();
    double? proteinGoal;
    if (userEntity != null && calorieGoal != null) {
      proteinGoal = MacroCalc.getTotalProteinsGoal(calorieGoal);
    }
    return proteinGoal;
  }

  /// The full derivation of the goal shown on the overview page, computed
  /// from the in-progress selection. Nothing has been written to Hive yet at
  /// this point in the flow.
  ///
  /// Runs through the same [KcalGoalBreakdownEntity.compute] the Settings
  /// transparency screen uses, so the number explained here is the number
  /// the app shows afterwards.
  KcalGoalBreakdownEntity? getOverviewBreakdown() {
    final userEntity = userSelection.toUserEntity();
    if (userEntity == null) return null;
    return KcalGoalBreakdownEntity.compute(
      user: userEntity,
      // No manual offset or logged activity exists during onboarding; both
      // become available once the user is in the app.
      totalKcalActivities: 0,
    );
  }

  /// Whether the calorie goal computed for the current onboarding
  /// selection has dropped below the research-backed floor for the user's
  /// hormonal profile. Used by the overview page to decide whether to
  /// surface the soft low-kcal warning.
  bool isOverviewBelowRecommendedKcalFloor() {
    final userEntity = userSelection.toUserEntity();
    final calorieGoal = getOverviewCalorieGoal();
    if (userEntity == null || calorieGoal == null) return false;
    return CalorieGoalCalc.isBelowRecommendedDailyKcalFloor(
      goalKcal: calorieGoal,
      gender: userEntity.gender,
      caloriesProfile: userEntity.caloriesProfile,
    );
  }

  /// The kcal floor the overview warning quotes back to the user. Falls
  /// back to the lower (female-typical) bound when the selection isn't
  /// resolvable yet, so the displayed number is always a sensible default.
  double getOverviewRecommendedKcalFloor() {
    final userEntity = userSelection.toUserEntity();
    if (userEntity == null) return Ranges.minRecommendedDailyKcalFemale;
    return CalorieGoalCalc.recommendedDailyKcalFloor(
      gender: userEntity.gender,
      caloriesProfile: userEntity.caloriesProfile,
    );
  }
}
