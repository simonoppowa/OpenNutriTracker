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
import 'package:opennutritracker/core/domain/usecase/add_user_activities_usecase.dart';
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

/// A write of [ActivityDetailBloc] that failed and left some of its
/// activities behind.
class ActivityNotUndoneException implements Exception {
  final Object cause;

  ActivityNotUndoneException(this.cause);

  @override
  String toString() => 'ActivityNotUndoneException: $cause';
}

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

  /// Stores the entries of [copyActivities]. Left out where a test copies
  /// none.
  final AddUserActivitiesUsecase? _addUserActivitiesUsecase;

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
    AddUserActivitiesUsecase? addUserActivities,
    GetTrackedDayUsecase? getTrackedDay,
    DeleteUserActivityUsecase? deleteUserActivity,
  }) : _addUserActivitiesUsecase = addUserActivities,
       _getTrackedDayUsecase = getTrackedDay,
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
          : getTotalKcalBurned(user, event.physicalActivity, quantityDefault);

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
  /// nothing was stored, so the caller does not report it as added. Throws
  /// [ActivityNotUndoneException] when it failed but the activity is still
  /// there, so the caller does not report it as not added either.
  ///
  /// A copy of an imported workout passes its [sourceReportedKcal] on, see
  /// [_newActivity].
  Future<bool> persistActivity(
    String quantityText,
    double totalKcalBurned,
    PhysicalActivityEntity activityEntity,
    DateTime day, {
    double? sourceReportedKcal,
  }) async {
    final activity = _newActivity(
      activityEntity,
      double.parse(quantityText),
      totalKcalBurned,
      day,
      sourceReportedKcal: sourceReportedKcal,
    );

    // The entry and its goal credit together, so no reconciliation or
    // boundary move lands between them (#1317). All or nothing, as for a
    // food (#1461): a retry after a failure must not log it twice.
    final written = await withTrackedDayLockOnProfile(() async {
      await _addUserActivityUsecase.addUserActivity(activity);
      await _creditOrUndo([activity], day);
      return true;
    });
    return written ?? false;
  }

  /// Copies [activities] to [day] as one step: all of them with their goal
  /// credit, or none.
  ///
  /// The calories are worked out anew for the user's weight today; a Custom
  /// activity keeps the ones typed in, and its minutes. Reading the user is
  /// part of the step, so a profile switch cannot land between it and the
  /// write.
  ///
  /// The activities are stored in one write, so a write that fails leaves
  /// nothing to undo. [ActivityNotUndoneException] says that some of them
  /// could not be deleted after a later failure; after any other error none
  /// is left, and the copy can be tried again.
  ///
  /// Completes with false when a profile switch overtook the copy and
  /// nothing was stored.
  Future<bool> copyActivities(
    List<UserActivityEntity> activities,
    DateTime day,
  ) async {
    final written = await withTrackedDayLockOnProfile(() async {
      final user = await _getUserUsecase.getUserData();
      final copies = [
        for (final UserActivityEntity(
              physicalActivityEntity: activity,
              :duration,
              :effectiveBurnedKcal,
              :sourceReportedKcal,
            )
            in activities)
          _newActivity(
            activity,
            activity.isCustom ? effectiveBurnedKcal : duration,
            getTotalKcalBurned(user, activity, duration),
            day,
            customDuration: duration,
            sourceReportedKcal: sourceReportedKcal,
          ),
      ];
      await _addUserActivitiesUsecase!.addUserActivities(copies);
      await _creditOrUndo(copies, day);
      return true;
    });
    return written ?? false;
  }

  /// A new entry of [activity] on [day]. [quantity] is its minutes, or the
  /// kcal of a Custom activity, for which [totalKcalBurned] is not used and
  /// [customDuration] is the minutes.
  ///
  /// [sourceReportedKcal] marks a copy of an imported workout: what comes
  /// from Apple Health or Health Connect is never sent anywhere. The record's
  /// id is not copied, or the importer would take the copy for the record.
  UserActivityEntity _newActivity(
    PhysicalActivityEntity activity,
    double quantity,
    double totalKcalBurned,
    DateTime day, {
    double customDuration = 0,
    double? sourceReportedKcal,
  }) {
    // Custom activities log the kcal directly: a new one has no duration, so
    // we store 0 there, and `userKcal` records the user's entered value so
    // the edit dialog can prefill it later.
    final isCustom = activity.isCustom;
    return UserActivityEntity(
      IdGenerator.getUniqueID(),
      isCustom ? customDuration : quantity,
      isCustom ? quantity : totalKcalBurned,
      day,
      activity,
      userKcal: isCustom ? quantity : null,
      sourceReportedKcal: sourceReportedKcal,
    );
  }

  /// Raises the goals of [day] by what the stored [activities] burned. When
  /// that fails, takes the activities back out and rethrows, as an
  /// [ActivityNotUndoneException] if some of them are still there.
  Future<void> _creditOrUndo(
    List<UserActivityEntity> activities,
    DateTime day,
  ) async {
    TrackedDayEntity? before;
    try {
      await _updateTrackedDay(
        day,
        _burnedKcalOf(activities),
        onBefore: (goals) => before = goals,
      );
    } catch (e, st) {
      if (await _undo(activities, day, before)) rethrow;
      Error.throwWithStackTrace(ActivityNotUndoneException(e), st);
    }
  }

  static double _burnedKcalOf(List<UserActivityEntity> activities) =>
      activities.fold(0, (sum, activity) => sum + activity.burnedKcal);

  /// Takes [activities] back out of [day], whose goals were [before].
  /// Returns whether all of them are gone. One that could not be deleted
  /// keeps its credit, so the goals still match what the day lists.
  Future<bool> _undo(
    List<UserActivityEntity> activities,
    DateTime day,
    TrackedDayEntity? before,
  ) async {
    // Each step on its own: one that fails must not keep the others from
    // running. The caller reports the failure that led here.
    Future<bool> attempt(Future<void> Function() step) async {
      try {
        await step();
        return true;
      } catch (e, st) {
        _log.severe('Rolling back a failed activity save failed', e, st);
        return false;
      }
    }

    final left = [
      for (final activity in activities)
        if (!await attempt(
          () async =>
              await _deleteUserActivityUsecase?.deleteUserActivity(activity),
        ))
          activity,
    ];
    if (before?.goalFromActiveEnergy ?? false) {
      // Nothing was added to goals from active energy (#1756), and writing
      // those of a past day again would take the marker off it.
      return left.isEmpty;
    }
    if (before != null) {
      final kcal = _burnedKcalOf(left);
      // A goal the day never had stays unset, unless there is credit for it.
      double? plus(double? goal, double credit) =>
          left.isEmpty ? goal : (goal ?? 0) + credit;
      await attempt(
        () => _addTrackedDayUsecase.updateDayCalorieGoal(
          day,
          before.calorieGoal + kcal,
        ),
      );
      // A day whose macro goals were set in grams gives no macro credit
      // for activities (#642).
      final credit = MacroGramGoals.activityShare(
        kcal,
        gramGoals: before.macroGoalsInGrams ?? false,
      );
      await attempt(
        () => _addTrackedDayUsecase.restoreDayMacroGoals(
          day,
          carbsGoal: plus(before.carbsGoal, credit.carbs),
          fatGoal: plus(before.fatGoal, credit.fat),
          proteinGoal: plus(before.proteinGoal, credit.protein),
          inGrams: before.macroGoalsInGrams,
        ),
      );
    } else if (left.isNotEmpty) {
      // It failed before anything was credited, at the latest while creating
      // the day's row.
      await attempt(
        () => _updateTrackedDay(day, _burnedKcalOf(left), onBefore: (_) {}),
      );
    }
    return left.isEmpty;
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
        day: day,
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

    await _addTrackedDayUsecase.increaseDayCalorieGoal(day, caloriesBurned);
    await _addTrackedDayUsecase.addDayActivityMacroGoals(day, caloriesBurned);
  }
}
