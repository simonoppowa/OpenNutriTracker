import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/custom_activity_template_entity.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_custom_activity_template_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_activity_templates_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/calc/met_calc.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

part 'activity_detail_event.dart';

part 'activity_detail_state.dart';

class ActivityDetailBloc
    extends Bloc<ActivityDetailEvent, ActivityDetailState> {
  static final _log = Logger('ActivityDetailBloc');

  final GetUserUsecase _getUserUsecase;
  final AddUserActivityUsecase _addUserActivityUsecase;
  final AddTrackedDayUsecase _addTrackedDayUsecase;
  final GetKcalGoalUsecase _getKcalGoalUsecase;
  final GetMacroGoalUsecase _getMacroGoalUsecase;
  final AddCustomActivityTemplateUsecase _addCustomActivityTemplateUsecase;
  final GetCustomActivityTemplatesUsecase _getCustomActivityTemplatesUsecase;

  /// These two take a half-stored activity back out; null only in tests.
  final GetTrackedDayUsecase? _getTrackedDayUsecase;
  final DeleteUserActivityUsecase? _deleteUserActivityUsecase;

  ActivityDetailBloc(
    this._getUserUsecase,
    this._addUserActivityUsecase,
    this._addTrackedDayUsecase,
    this._getKcalGoalUsecase,
    this._getMacroGoalUsecase,
    this._addCustomActivityTemplateUsecase,
    this._getCustomActivityTemplatesUsecase, {
    GetTrackedDayUsecase? getTrackedDay,
    DeleteUserActivityUsecase? deleteUserActivity,
  }) : _getTrackedDayUsecase = getTrackedDay,
       _deleteUserActivityUsecase = deleteUserActivity,
       super(ActivityDetailInitial()) {
    on<LoadActivityDetailEvent>((event, emit) async {
      emit(ActivityDetailLoadingState());
      // For Custom activities (#70), the quantity entered by the user is
      // kcal — not minutes — so we start the form blank rather than at a
      // 60-minute prefilled default that wouldn't make sense as a kcal
      // figure.
      final isCustom = event.physicalActivity.isCustom;
      final quantityDefault = isCustom ? 0.0 : 60.0;
      final user = await _getUserUsecase.getUserData();
      final totalBurnedKcal = isCustom
          ? 0.0
          : getTotalKcalBurned(
              user,
              event.physicalActivity,
              quantityDefault,
            );

      emit(
        ActivityDetailLoadedState(
          totalBurnedKcal,
          user,
          quantityDefault.toInt(),
        ),
      );
    });
  }

  double getTotalKcalBurned(
    UserEntity user,
    PhysicalActivityEntity physicalActivity,
    double duration,
  ) {
    // Custom activities (#70) don't compute via MET — the user enters
    // the kcal directly, and that figure is returned untouched.
    if (physicalActivity.isCustom) {
      return duration;
    }
    return METCalc.getTotalBurnedKcal(user, physicalActivity, duration);
  }

  /// Loads the user's saved Custom activity templates (#70 follow-up).
  ///
  /// Only meaningful when [PhysicalActivityEntity.isCustom] is true on
  /// the current activity — callers should branch on that before
  /// surfacing the picker UI. Returns the alphabetised list straight
  /// from the repository so the bottom sheet doesn't have to do its own
  /// sort.
  Future<List<CustomActivityTemplateEntity>> loadCustomActivityTemplates() {
    return _getCustomActivityTemplatesUsecase.getAllTemplates();
  }

  /// Persists a new Custom activity template (#70 follow-up).
  ///
  /// Called from the bottom sheet when the user ticks "Save as
  /// template" and presses Add. A blank [name] is rejected at the call
  /// site, so by the time this is reached the entity is safe to write.
  Future<void> saveCustomActivityTemplate(
    CustomActivityTemplateEntity entity,
  ) async {
    await withTrackedDayLockOnProfile(
      () => _addCustomActivityTemplateUsecase.addTemplate(entity),
    );
  }

  /// Completes once the activity and its goal credit are stored, so a
  /// caller refreshes after it: the write can wait for the tracked-day
  /// lock behind a reconciliation, a profile switch or an import (#1317).
  ///
  /// Completes with false when a profile switch overtook the write and
  /// nothing was stored, so the caller does not report it as added.
  Future<bool> persistActivity(
    String quantityText,
    double totalKcalBurned,
    PhysicalActivityEntity activityEntity,
    DateTime day,
  ) async {
    final parsedQuantity = double.parse(quantityText);
    // Custom activities log the kcal directly: duration is meaningless, so
    // we store 0 there, and `userKcal` records the user's entered value so
    // the edit dialog can prefill it later.
    final isCustom = activityEntity.isCustom;
    final duration = isCustom ? 0.0 : parsedQuantity;
    final burnedKcal = isCustom ? parsedQuantity : totalKcalBurned;

    final userActivityEntity = UserActivityEntity(
      IdGenerator.getUniqueID(),
      duration,
      burnedKcal,
      day,
      activityEntity,
      userKcal: isCustom ? parsedQuantity : null,
    );

    // The entry and its goal credit together, so no reconciliation or
    // boundary move lands between them (#1317). All or nothing, as for a
    // food (#1461): a retry after a failure must not log it twice.
    final written = await withTrackedDayLockOnProfile(() async {
      await _addUserActivityUsecase.addUserActivity(userActivityEntity);
      TrackedDayEntity? before;
      try {
        await _updateTrackedDay(
          day,
          burnedKcal,
          onBefore: (goals) => before = goals,
        );
      } catch (_) {
        await _rollBackActivity(userActivityEntity, day, before);
        rethrow;
      }
      return true;
    });
    return written ?? false;
  }

  /// Takes [activity] back out and puts the goals of [day] back to [before].
  /// Failing here is logged only: the caller reports the first failure.
  Future<void> _rollBackActivity(
    UserActivityEntity activity,
    DateTime day,
    TrackedDayEntity? before,
  ) async {
    try {
      await _deleteUserActivityUsecase?.deleteUserActivity(activity);
      if (before != null) {
        await _addTrackedDayUsecase.updateDayCalorieGoal(
          day,
          before.calorieGoal,
        );
        await _addTrackedDayUsecase.updateDayMacroGoals(
          day,
          carbsGoal: before.carbsGoal,
          fatGoal: before.fatGoal,
          proteinGoal: before.proteinGoal,
        );
      }
    } catch (e, st) {
      _log.severe('Rolling back a failed activity save failed', e, st);
    }
  }

  /// Hands [onBefore] the day as it stood before its goals were raised.
  Future<void> _updateTrackedDay(
    DateTime day,
    double caloriesBurned, {
    required void Function(TrackedDayEntity? goals) onBefore,
  }) async {
    final hasTrackedDay = await _addTrackedDayUsecase.hasTrackedDay(day);
    if (!hasTrackedDay) {
      // If the tracked day does not exist, create a new one
      final totalKcalGoal = await _getKcalGoalUsecase.getKcalGoal(
        totalKcalActivitiesParam: 0,
      ); // Exclude persisted activities
      final totalCarbsGoal = await _getMacroGoalUsecase.getCarbsGoal(
        totalKcalGoal,
      );
      final totalFatGoal = await _getMacroGoalUsecase.getFatsGoal(
        totalKcalGoal,
      );
      final totalProteinGoal = await _getMacroGoalUsecase.getProteinsGoal(
        totalKcalGoal,
      );

      await _addTrackedDayUsecase.addNewTrackedDayIfAbsent(
        day,
        totalKcalGoal,
        totalCarbsGoal,
        totalFatGoal,
        totalProteinGoal,
      );
    }
    onBefore(await _getTrackedDayUsecase?.getTrackedDay(day));

    final carbsIncrease = MacroCalc.getTotalCarbsGoal(caloriesBurned);
    final fatIncrease = MacroCalc.getTotalFatsGoal(caloriesBurned);
    final proteinIncrease = MacroCalc.getTotalProteinsGoal(caloriesBurned);

    await _addTrackedDayUsecase.increaseDayCalorieGoal(day, caloriesBurned);
    await _addTrackedDayUsecase.increaseDayMacroGoals(
      day,
      carbsAmount: carbsIncrease,
      fatAmount: fatIncrease,
      proteinAmount: proteinIncrease,
    );
  }
}
