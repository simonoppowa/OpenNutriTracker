import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_hip_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_waist_log_usecase.dart';
import 'package:opennutritracker/core/utils/calc/bmi_calc.dart';
import 'package:opennutritracker/core/utils/calc/waist_to_height_calc.dart';
import 'package:opennutritracker/core/utils/calc/waist_to_hip_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

part 'profile_event.dart';

part 'profile_state.dart';

class ProfileBloc extends Bloc<ProfileEvent, ProfileState> {
  /// Counts the loads, which run side by side: only the latest may show its
  /// result, or a slow one would bring back older values.
  int _latestLoad = 0;

  final GetUserUsecase _getUserUsecase;
  final AddUserUsecase _addUserUsecase;
  final AddTrackedDayUsecase _addTrackedDayUsecase;
  final GetConfigUsecase _getConfigUsecase;
  final GetKcalGoalUsecase _getKcalGoalUsecase;
  final GetMacroGoalUsecase _getMacroGoalUsecase;

  /// Null only in tests that do not look at the waist log.
  final GetWaistLogUsecase? _getWaistLogUsecase;

  /// Null only in tests that do not look at the hip log.
  final GetHipLogUsecase? _getHipLogUsecase;

  ProfileBloc(
    this._getUserUsecase,
    this._addUserUsecase,
    this._addTrackedDayUsecase,
    this._getConfigUsecase,
    this._getKcalGoalUsecase,
    this._getMacroGoalUsecase, {
    GetWaistLogUsecase? getWaistLogUsecase,
    GetHipLogUsecase? getHipLogUsecase,
  }) : _getWaistLogUsecase = getWaistLogUsecase,
       _getHipLogUsecase = getHipLogUsecase,
       super(ProfileInitial()) {
    Future<void> loadProfile(int load, Emitter<ProfileState> emit) async {
      final user = await _getUserUsecase.getUserData();
      final userBMIValue = BMICalc.getBMI(user);
      final userBMIEntity = UserBMIEntity(
        bmiValue: userBMIValue,
        nutritionalStatus: BMICalc.getNutritionalStatus(userBMIValue),
      );
      final userConfig = await _getConfigUsecase.getConfig();
      final waistLog = await _getWaistLogUsecase?.getAllEntries() ?? const [];
      final hipLog = await _getHipLogUsecase?.getAllEntries() ?? const [];

      if (load != _latestLoad) return;
      emit(
        ProfileLoadedState(
          userBMI: userBMIEntity,
          userEntity: user,
          bodyWeightUnit: userConfig.bodyWeightUnit,
          usesImperialHeightUnits: userConfig.usesImperialHeightUnits,
          usesImperialFoodUnits: userConfig.usesImperialFoodUnits,
          effectiveWaterGoalMl: userConfig.effectiveDailyWaterGoalMl(
            user.gender,
            caloriesProfile: user.caloriesProfile,
          ),
          showBmiCard: userConfig.showBmiCard,
          waistToHeightRatio: WaistToHeightCalc.getRatio(
            waistCm: waistLog.firstOrNull?.waistCm,
            heightCm: user.heightCM,
          ),
          waistToHipRatio: WaistToHipCalc.latestRatio(waistLog, hipLog),
        ),
      );
    }

    on<LoadProfileEvent>((event, emit) async {
      final load = ++_latestLoad;
      emit(ProfileLoadingState());
      try {
        await loadProfile(load, emit);
      } catch (error, stackTrace) {
        Logger(
          'ProfileBloc',
        ).severe('Loading the profile failed', error, stackTrace);
        // Caught here, it no longer reaches crash reports on its own.
        Sentry.captureException(error, stackTrace: stackTrace);
        if (load == _latestLoad) emit(ProfileFailedState());
      }
    });
  }

  Future<UserEntity> getUser() => _getUserUsecase.getUserData();

  /// Persist the opt-in calorie-deficit taper. Toggling re-runs the
  /// kcal-goal calc on today's tracked day so the saved goal reflects
  /// the new value immediately rather than waiting for the next day.
  Future<void> setCaloriesTaperEnabled(bool enabled) async {
    final startedOn = ProfileStamp.now();
    final user = await _getUserUsecase.getUserData();
    user.caloriesTaperEnabled = enabled;
    await _updateUser(user, startedOn);
  }

  Future<void> updateUser(UserEntity userEntity) =>
      _updateUser(userEntity, ProfileStamp.now());

  Future<void> _updateUser(
    UserEntity userEntity,
    ProfileStamp startedOn,
  ) async {
    final updated = await withTrackedDayLockOnProfile(() async {
      await _addUserUsecase.addUser(userEntity);
      await _updateTrackedDayCalorieGoal(userEntity, DateTime.now());
      // The recommended minimum follows the profile, and it also holds for
      // weekday targets on days logged ahead (#749).
      await locator<SettingsBloc>().updateDaysWithWeekdayTargets(const {});
      return true;
    }, startedOn: startedOn);
    if (updated != true) return;

    // Refresh Profile
    add(LoadProfileEvent());
    // Refresh Home Page
    locator<HomeBloc>().add(const LoadItemsEvent());
    // Refresh Diary Page
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(RefreshCalendarDayEvent());
    // Refresh Trends Page — preserve whatever range chip is currently
    // selected there rather than resetting it back to the 7-day default.
    final trendsBloc = locator<TrendsBloc>();
    final rangeDays = trendsBloc.state is TrendsLoaded
        ? (trendsBloc.state as TrendsLoaded).rangeDays
        : 7;
    trendsBloc.add(LoadTrendsEvent(rangeDays: rangeDays));
  }

  /// Writes the calorie goal of [user], and the macro goals made from it, to
  /// the row of [day], if there is one.
  Future<void> _updateTrackedDayCalorieGoal(UserEntity user, DateTime day) =>
      // The goal counts the day's activities, so it is read and written
      // with no boundary move between (#1317).
      withTrackedDayLock(() async {
        final hasTrackedDay = await _addTrackedDayUsecase.hasTrackedDay(day);
        if (hasTrackedDay) {
          final totalKcalGoal = await _getKcalGoalUsecase.getKcalGoal(
            userEntity: user,
            day: day,
          );

          await _addTrackedDayUsecase.updateDayGoals(
            day,
            calorieGoal: totalKcalGoal,
            carbsGoal: await _getMacroGoalUsecase.getCarbsGoal(totalKcalGoal),
            fatGoal: await _getMacroGoalUsecase.getFatsGoal(totalKcalGoal),
            proteinGoal: await _getMacroGoalUsecase.getProteinsGoal(
              totalKcalGoal,
            ),
          );
        }
      });
}
