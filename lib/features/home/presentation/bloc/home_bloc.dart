import 'dart:async';

import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/extra_meal_section.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/book_queued_water_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/move_intake_totals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intakes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/refresh_today_goals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_labels.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_nutrients.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/core/utils/widget/streak_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/water_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

part 'home_event.dart';

part 'home_state.dart';

class HomeBloc extends Bloc<HomeEvent, HomeState> {
  final GetConfigUsecase _getConfigUsecase;
  final AddConfigUsecase _addConfigUsecase;
  final GetIntakeUsecase _getIntakeUsecase;
  final DeleteIntakeUsecase _deleteIntakeUsecase;
  final UpdateIntakeUsecase _updateIntakeUsecase;
  final GetUserActivityUsecase _getUserActivityUsecase;
  final DeleteUserActivityUsecase _deleteUserActivityUsecase;
  final AddTrackedDayUsecase _addTrackedDayUseCase;
  final GetKcalGoalUsecase _getKcalGoalUsecase;
  final GetMacroGoalUsecase _getMacroGoalUsecase;
  final UpdateUserActivityUsecase _updateUserActivityUsecase;
  final GetUserUsecase _getUserUsecase;
  final GetWaterIntakeUsecase _getWaterIntakeUsecase;
  final AddWaterIntakeUsecase _addWaterIntakeUsecase;
  final DeleteWaterIntakeUsecase _deleteWaterIntakeUsecase;
  final CalorieWidgetStore _calorieWidgetStore;
  final GetTrackedDayUsecase? _getTrackedDayUsecase;

  /// Left out where a test deletes no section.
  final DeleteIntakesUsecase? _deleteIntakesUsecase;

  /// Moves an entry's totals to another day when an edit changes its date.
  /// Left out where a test only edits amounts.
  final MoveIntakeTotalsUsecase? _moveIntakeTotals;

  /// Left out where a test has no water widget.
  final BookQueuedWaterUsecase? _bookQueuedWater;

  DateTime currentDay = DateTime.now();

  /// The logical day whose stored goals are the live ones, null before the
  /// first load. The app start and a profile switch see to that day's.
  DateTime? _goalsDay;

  /// Counts the loads, which run side by side: only the latest may show its
  /// result, or a slow one would bring back older numbers.
  int _latestLoad = 0;

  /// The profile the shown entries were read from, null before the first load.
  ProfileStamp? _loadedOn;

  /// Whether what is shown belongs to the active profile. After a profile
  /// switch it does not until the reload is done, and a change made there must
  /// not reach the new profile.
  bool get showsActiveProfile => _loadedOn?.isCurrent ?? true;

  HomeBloc(
    this._getConfigUsecase,
    this._addConfigUsecase,
    this._getIntakeUsecase,
    this._deleteIntakeUsecase,
    this._updateIntakeUsecase,
    this._getUserActivityUsecase,
    this._deleteUserActivityUsecase,
    this._addTrackedDayUseCase,
    this._getKcalGoalUsecase,
    this._getMacroGoalUsecase,
    this._updateUserActivityUsecase,
    this._getUserUsecase,
    this._getWaterIntakeUsecase,
    this._addWaterIntakeUsecase,
    this._deleteWaterIntakeUsecase, {
    CalorieWidgetStore? calorieWidgetStore,
    GetTrackedDayUsecase? getTrackedDayUsecase,
    DeleteIntakesUsecase? deleteIntakes,
    MoveIntakeTotalsUsecase? moveIntakeTotals,
    BookQueuedWaterUsecase? bookQueuedWater,
  }) : _calorieWidgetStore = calorieWidgetStore ?? HomeWidgetCalorieStore(),
       _getTrackedDayUsecase = getTrackedDayUsecase,
       _deleteIntakesUsecase = deleteIntakes,
       _moveIntakeTotals = moveIntakeTotals,
       _bookQueuedWater = bookQueuedWater,
       super(HomeInitial()) {
    Future<void> loadItems(int load, Emitter<HomeState> emit) async {
      final loadedOn = ProfileStamp.now();
      // A profile switch or delete-all may clear the widget while this
      // load is still reading; the store then drops what it read.
      final widgetGeneration = _calorieWidgetStore.generation;
      final profileId = _bookQueuedWater?.profileId;

      final configData = await _getConfigUsecase.getConfig();
      final dayStartOffsetHours = configData.dayStartOffsetHours;
      final dayStartOffsetMinutes = configData.dayStartOffsetMinutes;
      // #139: the bloc's "current day" is the logical day, so day-change
      // detection on app resume respects the user's configured boundary.
      // The follow-up to #139 routes the boundary through total minutes
      // so a 04:30 setting is honoured exactly.
      final loadDay = DayBoundaryCalc.currentLogicalDayMinutes(
        configData.dayStartOffsetTotalMinutes,
      );
      currentDay = loadDay;
      final usesImperialUnits = configData.usesImperialFoodUnits;
      final bodyWeightUnit = configData.bodyWeightUnit;
      final showDisclaimerDialog = !configData.hasAcceptedDisclaimer;
      final showMealMacros = configData.showMealMacros;
      final showActivityTracking = configData.showActivityTracking;

      final breakfastIntakeList = await _getIntakeUsecase
          .getTodayBreakfastIntake(
            dayStartOffsetHours: dayStartOffsetHours,
            dayStartOffsetMinutes: dayStartOffsetMinutes,
          );
      final totalBreakfastKcal = getTotalKcal(breakfastIntakeList);
      final totalBreakfastCarbs = getTotalCarbs(breakfastIntakeList);
      final totalBreakfastFats = getTotalFats(breakfastIntakeList);
      final totalBreakfastProteins = getTotalProteins(breakfastIntakeList);

      final lunchIntakeList = await _getIntakeUsecase.getTodayLunchIntake(
        dayStartOffsetHours: dayStartOffsetHours,
        dayStartOffsetMinutes: dayStartOffsetMinutes,
      );
      final totalLunchKcal = getTotalKcal(lunchIntakeList);
      final totalLunchCarbs = getTotalCarbs(lunchIntakeList);
      final totalLunchFats = getTotalFats(lunchIntakeList);
      final totalLunchProteins = getTotalProteins(lunchIntakeList);

      final dinnerIntakeList = await _getIntakeUsecase.getTodayDinnerIntake(
        dayStartOffsetHours: dayStartOffsetHours,
        dayStartOffsetMinutes: dayStartOffsetMinutes,
      );
      final totalDinnerKcal = getTotalKcal(dinnerIntakeList);
      final totalDinnerCarbs = getTotalCarbs(dinnerIntakeList);
      final totalDinnerFats = getTotalFats(dinnerIntakeList);
      final totalDinnerProteins = getTotalProteins(dinnerIntakeList);

      final snackIntakeList = await _getIntakeUsecase.getTodaySnackIntake(
        dayStartOffsetHours: dayStartOffsetHours,
        dayStartOffsetMinutes: dayStartOffsetMinutes,
      );
      final totalSnackKcal = getTotalKcal(snackIntakeList);
      final totalSnackCarbs = getTotalCarbs(snackIntakeList);
      final totalSnackFats = getTotalFats(snackIntakeList);
      final totalSnackProteins = getTotalProteins(snackIntakeList);

      final extraMealIntakes = await _getIntakeUsecase.getTodayExtraMealIntakes(
        dayStartOffsetHours: dayStartOffsetHours,
        dayStartOffsetMinutes: dayStartOffsetMinutes,
      );

      final totalKcalIntake =
          totalBreakfastKcal +
          totalLunchKcal +
          totalDinnerKcal +
          totalSnackKcal +
          getTotalKcal(extraMealIntakes);
      final totalCarbsIntake =
          totalBreakfastCarbs +
          totalLunchCarbs +
          totalDinnerCarbs +
          totalSnackCarbs +
          getTotalCarbs(extraMealIntakes);
      final totalFatsIntake =
          totalBreakfastFats +
          totalLunchFats +
          totalDinnerFats +
          totalSnackFats +
          getTotalFats(extraMealIntakes);
      final totalProteinsIntake =
          totalBreakfastProteins +
          totalLunchProteins +
          totalDinnerProteins +
          totalSnackProteins +
          getTotalProteins(extraMealIntakes);

      final userActivities = await _getUserActivityUsecase.getTodayUserActivity(
        dayStartOffsetHours: dayStartOffsetHours,
        dayStartOffsetMinutes: dayStartOffsetMinutes,
      );
      final totalKcalActivities = userActivities
          .map((activity) => activity.burnedKcal)
          .toList()
          .sum;

      final waterIntakes = await _getWaterIntakeUsecase.getTodayEntries(
        dayStartOffsetTotalMinutes: configData.dayStartOffsetTotalMinutes,
      );
      final totalWaterMl = waterIntakes
          .map((entry) => entry.amountMl)
          .fold<int>(0, (sum, ml) => sum + ml);

      final user = await _getUserUsecase.getUserData();
      // As a UTC label: where clocks change at midnight, [loadDay] can be
      // 01:00, which would read as a moment and not as the day it names.
      final dayLabel = DateTime.utc(loadDay.year, loadDay.month, loadDay.day);
      final totalKcalGoal = await _getKcalGoalUsecase.getKcalGoal(
        userEntity: user,
        day: dayLabel,
      );
      final totalCarbsGoal = await _getMacroGoalUsecase.getCarbsGoal(
        totalKcalGoal,
      );
      final totalFatsGoal = await _getMacroGoalUsecase.getFatsGoal(
        totalKcalGoal,
      );
      final totalProteinsGoal = await _getMacroGoalUsecase.getProteinsGoal(
        totalKcalGoal,
      );

      final waterGoalMl = configData.effectiveDailyWaterGoalMl(
        user.gender,
        caloriesProfile: user.caloriesProfile,
      );

      final totalKcalLeft = CalorieGoalCalc.getDailyKcalLeft(
        totalKcalGoal,
        totalKcalIntake,
      );

      // #150: derive recommended per-meal kcal targets from the saved share.
      final breakfastKcalTarget = configData.targetKcalForMeal(
        ConfigEntity.mealKeyBreakfast,
        totalKcalGoal,
      );
      final lunchKcalTarget = configData.targetKcalForMeal(
        ConfigEntity.mealKeyLunch,
        totalKcalGoal,
      );
      final dinnerKcalTarget = configData.targetKcalForMeal(
        ConfigEntity.mealKeyDinner,
        totalKcalGoal,
      );
      final snackKcalTarget = configData.targetKcalForMeal(
        ConfigEntity.mealKeySnack,
        totalKcalGoal,
      );

      if (load != _latestLoad) return;
      _loadedOn = loadedOn;
      emit(
        HomeLoadedState(
          showDisclaimerDialog: showDisclaimerDialog,
          totalKcalDaily: totalKcalGoal,
          kcalTargetWeekday:
              configData.weekdayKcalTargets.containsKey(dayLabel.weekday)
              ? dayLabel.weekday
              : null,
          totalKcalLeft: totalKcalLeft,
          totalKcalSupplied: totalKcalIntake,
          totalKcalBurned: totalKcalActivities,
          totalCarbsIntake: totalCarbsIntake,
          totalFatsIntake: totalFatsIntake,
          totalCarbsGoal: totalCarbsGoal,
          totalFatsGoal: totalFatsGoal,
          totalProteinsGoal: totalProteinsGoal,
          totalProteinsIntake: totalProteinsIntake,
          breakfastIntakeList: breakfastIntakeList,
          lunchIntakeList: lunchIntakeList,
          dinnerIntakeList: dinnerIntakeList,
          snackIntakeList: snackIntakeList,
          extraMeals: ExtraMealSection.build(
            configured: configData.extraMeals,
            dayIntakes: extraMealIntakes,
          ),
          userActivityList: userActivities,
          usesImperialUnits: usesImperialUnits,
          bodyWeightUnit: bodyWeightUnit,
          showActivityTracking: showActivityTracking,
          showMealMacros: showMealMacros,
          userWeightKg: user.weightKG,
          breakfastKcalTarget: breakfastKcalTarget,
          lunchKcalTarget: lunchKcalTarget,
          dinnerKcalTarget: dinnerKcalTarget,
          snackKcalTarget: snackKcalTarget,
          breakfastSharePct:
              configData.mealKcalSharesPct[ConfigEntity.mealKeyBreakfast] ?? 0,
          lunchSharePct:
              configData.mealKcalSharesPct[ConfigEntity.mealKeyLunch] ?? 0,
          dinnerSharePct:
              configData.mealKcalSharesPct[ConfigEntity.mealKeyDinner] ?? 0,
          snackSharePct:
              configData.mealKcalSharesPct[ConfigEntity.mealKeySnack] ?? 0,
          userGender: user.gender,
          userCaloriesProfile: user.caloriesProfile,
          waterMlToday: totalWaterMl,
          waterGoalMl: waterGoalMl,
          waterIntakes: waterIntakes,
        ),
      );
      // Not awaited: Home has what it shows, and the lock may be held.
      unawaited(_refreshGoalsOfStartedDay(loadDay));
      await _publishStreakWidget(
        logicalDay: loadDay,
        offsetMinutes: configData.dayStartOffsetTotalMinutes,
        generation: widgetGeneration,
        hidden: !configData.showEnergyAndMacros,
      );
      await _publishWaterWidget(
        WaterWidgetSnapshot.fromHome(
          intakeMl: totalWaterMl,
          goalMl: waterGoalMl,
          offsetMinutes: configData.dayStartOffsetTotalMinutes,
          logicalDay: loadDay,
          usesFluidOunces: usesImperialUnits,
          profileId: profileId,
        ),
        generation: widgetGeneration,
      );
      await _publishCalorieWidget(
        consumedKcal: totalKcalIntake,
        goalKcal: totalKcalGoal,
        // The day this load read, not the one it finishes in: a load that
        // crosses the day boundary publishes the old day's figures under
        // the old day, which the widget expires at once instead of
        // showing them as the new day's.
        offsetMinutes: configData.dayStartOffsetTotalMinutes,
        logicalDay: loadDay,
        generation: widgetGeneration,
        figuresHidden: !configData.showEnergyAndMacros,
        macros: CalorieWidgetMacros(
          proteinIntakeG: totalProteinsIntake.round(),
          proteinGoalG: totalProteinsGoal.round(),
          carbsIntakeG: totalCarbsIntake.round(),
          carbsGoalG: totalCarbsGoal.round(),
          fatsIntakeG: totalFatsIntake.round(),
          fatsGoalG: totalFatsGoal.round(),
        ),
        water: CalorieWidgetWater(intakeMl: totalWaterMl, goalMl: waterGoalMl),
        nutrients: await _widgetNutrients(
          intakes: [
            ...breakfastIntakeList,
            ...lunchIntakeList,
            ...dinnerIntakeList,
            ...snackIntakeList,
            ...extraMealIntakes,
          ],
          visibility: configData.nutrientPanelVisibility,
          user: user,
          day: loadDay,
        ),
      );
    }

    on<LoadItemsEvent>((event, emit) async {
      final load = ++_latestLoad;
      emit(HomeLoadingState());
      // Home loads when the app starts, comes back or changes the profile.
      // Not awaited: the lock it needs may be held.
      unawaited(_addWaterFromWidget());
      try {
        await loadItems(load, emit);
      } catch (error, stackTrace) {
        Logger('HomeBloc').severe('Loading Home failed', error, stackTrace);
        // Caught here, it no longer reaches crash reports on its own.
        Sentry.captureException(error, stackTrace: stackTrace);
        // Not when Home is shown already and only its widget write failed.
        if (load == _latestLoad && state is HomeLoadingState) {
          emit(HomeFailedState());
        }
      }
    });
  }

  /// The whole history, so the widget is not capped by the range chip that
  /// happens to be picked on Trends.
  Future<void> _publishStreakWidget({
    required DateTime logicalDay,
    required int offsetMinutes,
    required int generation,
    required bool hidden,
  }) async {
    try {
      if (hidden) {
        await _calorieWidgetStore.writeStreak(
          const StreakWidgetSnapshot.hidden(),
          CalorieWidgetLabels.appStrings(),
          generation: generation,
        );
        return;
      }
      final trackedDays = await _getTrackedDayUsecase?.getTrackedDaysByRange(
        DateTime(2000),
        DateTime(logicalDay.year, logicalDay.month, logicalDay.day, 23, 59, 59),
      );
      if (trackedDays == null) return;
      await _calorieWidgetStore.writeStreak(
        StreakWidgetSnapshot.fromTrackedDays(
          trackedDays,
          logicalDay: logicalDay,
          offsetMinutes: offsetMinutes,
        ),
        CalorieWidgetLabels.appStrings(),
        generation: generation,
      );
    } catch (_) {
      // A widget write must not block the home screen.
    }
  }

  Future<void> _publishWaterWidget(
    WaterWidgetSnapshot water, {
    required int generation,
  }) async {
    try {
      await _calorieWidgetStore.writeWater(
        water,
        CalorieWidgetLabels.appStrings(),
        generation: generation,
      );
    } catch (_) {
      // A widget write must not block the home screen.
    }
  }

  /// Brings the row of [today] up to the live goals when the day started
  /// while the app was open, and reloads the Diary, which shows the row. A
  /// day planned ahead has one with the goals of the time it was planned.
  Future<void> _refreshGoalsOfStartedDay(DateTime today) async {
    final previous = _goalsDay;
    _goalsDay = today;
    if (previous == null || CalendarDayCalc.daysBetween(previous, today) == 0) {
      return;
    }
    try {
      await withTrackedDayLockOnProfile(
        RefreshTodayGoalsUsecase(
          _getConfigUsecase,
          _addTrackedDayUseCase,
          _getKcalGoalUsecase,
          _getMacroGoalUsecase,
        ).refreshTodayGoals,
      );
      await _updateDiaryPage(today);
    } catch (e, stack) {
      // The next load tries again.
      _goalsDay = previous;
      Logger('HomeBloc').warning('Could not refresh the goals', e, stack);
    }
  }

  /// The panel nutrients for the widget, from the intakes this load has
  /// already read. The one extra read is the day's tracked row, for the
  /// person's own nutrient goals. If it fails the goals fall back to the
  /// references, and if the sums fail the widget gets no nutrients; the
  /// ring, macros and water are written either way.
  Future<List<CalorieWidgetNutrient>> _widgetNutrients({
    required List<IntakeEntity> intakes,
    required Map<String, bool> visibility,
    required UserEntity user,
    required DateTime day,
  }) async {
    try {
      TrackedDayEntity? trackedDay;
      try {
        trackedDay = await _getTrackedDayUsecase?.getTrackedDay(day);
      } catch (_) {
        trackedDay = null;
      }
      return CalorieWidgetNutrients.forDay(
        intakes: intakes,
        visibility: visibility,
        user: user,
        trackedDay: trackedDay,
      );
    } catch (_) {
      return const [];
    }
  }

  Future<void> _publishCalorieWidget({
    required double consumedKcal,
    required double goalKcal,
    required int offsetMinutes,
    required DateTime logicalDay,
    required int generation,
    required bool figuresHidden,
    CalorieWidgetMacros? macros,
    CalorieWidgetWater? water,
    List<CalorieWidgetNutrient> nutrients = const [],
  }) async {
    final snapshot = CalorieWidgetSnapshot.fromHome(
      consumedKcal: consumedKcal,
      goalKcal: goalKcal,
      offsetMinutes: offsetMinutes,
      logicalDay: logicalDay,
      macros: macros,
      figuresHidden: figuresHidden,
      water: water,
      nutrients: nutrients,
    );
    try {
      await _calorieWidgetStore.write(
        snapshot,
        CalorieWidgetLabels.forAppLocale(snapshot),
        generation: generation,
      );
    } catch (_) {
      // A widget write must not block the home screen.
    }
  }

  double getTotalKcal(List<IntakeEntity> intakeList) =>
      intakeList.map((intake) => intake.totalKcal).toList().sum;

  double getTotalCarbs(List<IntakeEntity> intakeList) =>
      intakeList.map((intake) => intake.totalCarbsGram).toList().sum;

  double getTotalFats(List<IntakeEntity> intakeList) =>
      intakeList.map((intake) => intake.totalFatsGram).toList().sum;

  double getTotalProteins(List<IntakeEntity> intakeList) =>
      intakeList.map((intake) => intake.totalProteinsGram).toList().sum;

  /// Moves a logged food to the [type] meal. The day's totals count all meals
  /// together, so they stay as they are. After a profile switch overtook it,
  /// nothing is moved.
  Future<void> moveIntakeItem(String intakeId, IntakeTypeEntity type) async {
    if (!showsActiveProfile) return;
    await withTrackedDayLockOnProfile(
      () => _updateIntakeUsecase.moveIntake(intakeId, type),
    );
  }

  void saveConfigData(bool acceptedDisclaimer) async {
    _addConfigUsecase.setConfigDisclaimer(acceptedDisclaimer);
  }

  // The writes below complete with false when nothing was changed, so the
  // caller does not report them as done: a profile switch overtook them, or
  // the entry to edit is gone.

  /// Applies [fields] — `amount`, `unit`, `dateTime` — to the entry and keeps
  /// the day totals in step. `movedTo` is the day the edit moved the entry
  /// to, or null when it stayed on its day.
  Future<({bool stored, DateTime? movedTo})> updateIntakeItem(
    String intakeId,
    Map<String, dynamic> fields,
  ) async {
    assert(
      _moveIntakeTotals != null || !fields.containsKey('dateTime'),
      'Without it, the totals stay on the day the entry left',
    );
    if (!showsActiveProfile) return (stored: false, movedTo: null);
    // The day, the entry and its row under one lock, so no boundary move
    // or reconciliation lands between them (#1317).
    final updated = await _changeEntry(
      intakeId: intakeId,
      () async {
        final stored = await _getIntakeUsecase.getIntakeById(intakeId);
        return stored == null ? null : _dayOfEntry(stored.dateTime);
      },
      (dateTime) async {
        // Get old intake values
        final oldIntakeObject = await _getIntakeUsecase.getIntakeById(intakeId);
        if (oldIntakeObject == null) return null;
        final newIntakeObject = await _updateIntakeUsecase.updateIntake(
          intakeId,
          fields,
        );
        if (newIntakeObject == null) return null;
        final movedTo = await _moveIntakeTotals?.dayMovedTo(
          oldIntakeObject,
          newIntakeObject,
        );
        if (movedTo != null) {
          // A new date or time lists the entry under another day: its
          // totals leave this day's row for that day's.
          await _moveIntakeTotals!.move(
            fromDay: dateTime,
            before: oldIntakeObject,
            after: newIntakeObject,
          );
        } else {
          await _updateIntakeTotals(dateTime, oldIntakeObject, newIntakeObject);
        }
        return (day: dateTime, movedTo: movedTo);
      },
    );
    if (updated == null) return (stored: false, movedTo: null);
    _updateDiaryPage(updated.day);
    return (stored: true, movedTo: updated.movedTo);
  }

  Future<void> _updateIntakeTotals(
    DateTime dateTime,
    IntakeEntity oldIntakeObject,
    IntakeEntity newIntakeObject,
  ) async {
    if (oldIntakeObject.amount > newIntakeObject.amount) {
      // Amounts shrunk
      await _addTrackedDayUseCase.removeDayCaloriesTracked(
        dateTime,
        oldIntakeObject.totalKcal - newIntakeObject.totalKcal,
      );
      await _addTrackedDayUseCase.removeDayMacrosTracked(
        dateTime,
        carbsTracked:
            oldIntakeObject.totalCarbsGram - newIntakeObject.totalCarbsGram,
        fatTracked:
            oldIntakeObject.totalFatsGram - newIntakeObject.totalFatsGram,
        proteinTracked:
            oldIntakeObject.totalProteinsGram -
            newIntakeObject.totalProteinsGram,
      );
    } else if (newIntakeObject.amount > oldIntakeObject.amount) {
      // Amounts gained
      await _addTrackedDayUseCase.addDayCaloriesTracked(
        dateTime,
        newIntakeObject.totalKcal - oldIntakeObject.totalKcal,
      );
      await _addTrackedDayUseCase.addDayMacrosTracked(
        dateTime,
        carbsTracked:
            newIntakeObject.totalCarbsGram - oldIntakeObject.totalCarbsGram,
        fatTracked:
            newIntakeObject.totalFatsGram - oldIntakeObject.totalFatsGram,
        proteinTracked:
            newIntakeObject.totalProteinsGram -
            oldIntakeObject.totalProteinsGram,
      );
    }
  }

  Future<bool> deleteIntakeItem(IntakeEntity intakeEntity) async {
    if (!showsActiveProfile) return false;
    // Held across the day, the entry and its row (#1317).
    final dateTime = await _changeEntry(
      intakeId: intakeEntity.id,
      () => _dayOfEntry(intakeEntity.dateTime),
      (dateTime) async {
        await _deleteIntakeUsecase.deleteIntake(intakeEntity);
        await _addTrackedDayUseCase.removeDayCaloriesTracked(
          dateTime,
          intakeEntity.totalKcal,
        );
        await _addTrackedDayUseCase.removeDayMacrosTracked(
          dateTime,
          carbsTracked: intakeEntity.totalCarbsGram,
          fatTracked: intakeEntity.totalFatsGram,
          proteinTracked: intakeEntity.totalProteinsGram,
        );
        return dateTime;
      },
    );

    if (dateTime == null) return false;
    _updateDiaryPage(dateTime);
    return true;
  }

  /// Deletes a meal section as one step: see [DeleteIntakesUsecase]. Its
  /// [intakes] are all listed on [day], and [startedOn] is their profile.
  Future<bool> deleteSection(
    List<IntakeEntity> intakes,
    DateTime day, {
    required ProfileStamp startedOn,
  }) async {
    if (!showsActiveProfile) return false;
    final stored = await withTrackedDayLockOnProfile(() async {
      await _deleteIntakesUsecase!.deleteIntakes(intakes, day);
      return true;
    }, startedOn: startedOn);
    if (stored == null) return false;
    _updateDiaryPage(day);
    return true;
  }

  Future<bool> deleteUserActivityItem(UserActivityEntity activityEntity) async {
    if (!showsActiveProfile) return false;
    // Held across the day, the entry and its goal (#1317).
    final dateTime = await _changeEntry(
      activityId: activityEntity.id,
      () => _dayOfActivity(activityEntity),
      (dateTime) async {
        final deleted = await _deleteUserActivityUsecase.deleteUserActivity(
          activityEntity,
        );
        if (deleted == null) return dateTime;
        await _addTrackedDayUseCase.reduceDayCalorieGoal(
          dateTime,
          deleted.burnedKcal,
        );

        await _addTrackedDayUseCase.addDayActivityMacroGoals(
          dateTime,
          -deleted.burnedKcal,
        );
        return dateTime;
      },
    );
    if (dateTime == null) return false;
    _updateDiaryPage(dateTime);
    add(
      const LoadItemsEvent(),
    ); // #208: Reload home page to remove activity indicator
    return true;
  }

  Future<bool> updateUserActivityItem(
    UserActivityEntity activityEntity,
    double newDuration,
  ) async {
    if (!showsActiveProfile) return false;
    // Held across the day, the entry and its goal (#1317).
    final dateTime = await _changeEntry(
      activityId: activityEntity.id,
      () => _dayOfActivity(activityEntity),
      (dateTime) async {
        final current = await _updateUserActivityUsecase.currentActivity(
          activityEntity,
        );
        final newActivity = await _updateUserActivityUsecase.updateUserActivity(
          current,
          newDuration,
        );
        assert(newActivity != null);
        final kcalDiff = newActivity!.burnedKcal - current.burnedKcal;
        if (kcalDiff > 0) {
          await _addTrackedDayUseCase.increaseDayCalorieGoal(
            dateTime,
            kcalDiff,
          );
          await _addTrackedDayUseCase.addDayActivityMacroGoals(
            dateTime,
            kcalDiff,
          );
        } else if (kcalDiff < 0) {
          await _addTrackedDayUseCase.reduceDayCalorieGoal(
            dateTime,
            kcalDiff.abs(),
          );
          await _addTrackedDayUseCase.addDayActivityMacroGoals(
            dateTime,
            kcalDiff,
          );
        }
        return dateTime;
      },
    );
    if (dateTime == null) return false;
    _updateDiaryPage(dateTime);
    return true;
  }

  Future<void> _updateDiaryPage(DateTime day) async {
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(RefreshCalendarDayEvent());
  }

  /// Logs a single water intake entry and reloads the home view so the
  /// chip updates immediately, and Trends, which charts the water. The dialog
  /// itself only owns the slider value; persistence and recomputation flow
  /// back through the bloc. Stores nothing if a profile switch overtook it.
  Future<void> addWaterIntake(int amountMl) async {
    if (amountMl <= 0) return;
    final entry = WaterIntakeEntity(
      id: 'water-${DateTime.now().microsecondsSinceEpoch}',
      dateTime: DateTime.now(),
      amountMl: amountMl,
    );
    final stored = await withTrackedDayLockOnProfile(() async {
      if (!showsActiveProfile) return false;
      await _addWaterIntakeUsecase.addEntry(entry);
      return true;
    });
    if (stored != true) return;
    add(const LoadItemsEvent());
    reloadDiaryAndTrends();
  }

  /// Stores the water logged on the home-screen widget since the last load
  /// and shows it. The load this starts finds nothing more to store.
  Future<void> _addWaterFromWidget() async {
    try {
      if (await _bookQueuedWater?.book() != true || isClosed) return;
      add(const LoadItemsEvent());
      reloadDiaryAndTrends();
    } catch (error, stackTrace) {
      // What was not stored is still queued, and the next load tries again.
      Logger(
        'HomeBloc',
      ).severe('Adding the widget\'s water failed', error, stackTrace);
      Sentry.captureException(error, stackTrace: stackTrace);
    }
  }

  /// Rolls back the most recent water entry for the configured logical
  /// day. Returns whether anything was deleted, so the dialog can react
  /// without re-reading state.
  Future<bool> undoLastWaterIntake() async {
    if (!showsActiveProfile) return false;
    final deleted = await withTrackedDayLockOnProfile(() async {
      final config = await _getConfigUsecase.getConfig();
      final entries = await _getWaterIntakeUsecase.getTodayEntries(
        dayStartOffsetTotalMinutes: config.dayStartOffsetTotalMinutes,
      );
      if (entries.isEmpty) return false;
      // In the order they were logged. Their clocks can disagree with it after
      // a flight (#1309).
      await _deleteWaterIntakeUsecase.deleteEntry(entries.last.id);
      return true;
    });
    if (deleted != true) return false;
    add(const LoadItemsEvent());
    reloadDiaryAndTrends();
    return true;
  }

  /// Runs [change], which writes one entry and its share of the day it is
  /// listed under ([dayOf], null when it is gone), under the tracked-day lock.
  /// When it fails, neither is left changed. Returns null when a profile
  /// switch overtook it.
  Future<T?> _changeEntry<T>(
    Future<DateTime?> Function() dayOf,
    Future<T?> Function(DateTime day) change, {
    String? intakeId,
    String? activityId,
  }) => withTrackedDayLockOnProfile<T?>(() async {
    final day = await dayOf();
    if (day == null) return null;
    return _addTrackedDayUseCase.changeEntryOnDay(
      day,
      () => change(day),
      intakeId: intakeId,
      activityId: activityId,
    );
  });

  /// The day an entry logged at [moment] is listed under, whose row its
  /// calories and macros are on. Not "today": Home can still show the entries
  /// of yesterday when the day changed while it was open. #139: before the
  /// time a day starts at, an entry counts for the day before.
  ///
  /// [clockReading] as in [DayBoundaryCalc.dayLabelOf].
  Future<DateTime> _dayOfEntry(
    DateTime moment, {
    bool clockReading = false,
  }) async {
    final config = await _getConfigUsecase.getConfig();
    return DayBoundaryCalc.dayLabelOf(
      moment,
      config.dayStartOffsetTotalMinutes,
      clockReading: clockReading,
    );
  }

  /// [_dayOfEntry] of [activity]. An imported workout has a real start time,
  /// also when that is midnight.
  Future<DateTime> _dayOfActivity(UserActivityEntity activity) =>
      _dayOfEntry(activity.date, clockReading: activity.externalId != null);
}
