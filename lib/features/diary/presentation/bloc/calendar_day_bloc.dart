import 'package:equatable/equatable.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/extra_meal_section.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intakes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/move_intake_totals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

part 'calendar_day_event.dart';

part 'calendar_day_state.dart';

class CalendarDayBloc extends Bloc<CalendarDayEvent, CalendarDayState> {
  static final _log = Logger('CalendarDayBloc');

  final GetUserActivityUsecase _getUserActivityUsecase;
  final GetIntakeUsecase _getIntakeUsecase;
  final DeleteIntakeUsecase _deleteIntakeUsecase;
  final DeleteUserActivityUsecase _deleteUserActivityUsecase;
  final GetTrackedDayUsecase _getTrackedDayUsecase;
  final AddTrackedDayUsecase _addTrackedDayUsecase;
  final UpdateIntakeUsecase _updateIntakeUsecase;
  final UpdateUserActivityUsecase _updateUserActivityUsecase;
  final GetConfigUsecase _getConfigUsecase;
  final AddConfigUsecase _addConfigUsecase;

  /// Left out where a test deletes no section.
  final DeleteIntakesUsecase? _deleteIntakesUsecase;

  /// Moves an entry's totals to another day when an edit changes its date.
  /// Left out where a test only edits amounts.
  final MoveIntakeTotalsUsecase? _moveIntakeTotals;

  DateTime? _currentDay;

  /// Counts the loads, of any day: only the latest may show its result.
  int _latestLoad = 0;

  /// The profile the shown entries were read from, null before the first load.
  ProfileStamp? _loadedOn;

  /// Whether what is shown belongs to the active profile. After a profile
  /// switch it does not until the reload is done, and a change made there must
  /// not reach the new profile.
  bool get showsActiveProfile => _loadedOn?.isCurrent ?? true;

  CalendarDayBloc(
    this._getUserActivityUsecase,
    this._getIntakeUsecase,
    this._deleteIntakeUsecase,
    this._deleteUserActivityUsecase,
    this._getTrackedDayUsecase,
    this._addTrackedDayUsecase,
    this._updateIntakeUsecase,
    this._updateUserActivityUsecase,
    this._getConfigUsecase,
    this._addConfigUsecase, {
    DeleteIntakesUsecase? deleteIntakes,
    MoveIntakeTotalsUsecase? moveIntakeTotals,
  }) : _deleteIntakesUsecase = deleteIntakes,
       _moveIntakeTotals = moveIntakeTotals,
       super(CalendarDayInitial()) {
    on<LoadCalendarDayEvent>((event, emit) async {
      emit(CalendarDayLoading());
      final day = _dateLabel(event.day);
      _currentDay = day;
      await _tryLoadCalendarDay(day, emit);
    });

    on<RefreshCalendarDayEvent>((event, emit) async {
      if (_currentDay != null) {
        emit(CalendarDayLoading());
        await _tryLoadCalendarDay(_currentDay!, emit);
      }
    });
  }

  /// The Diary cell [day] names, as the midnight label the tracked-day
  /// lookup and writes expect (#1317).
  ///
  /// The intake and activity queries read only the calendar date of
  /// [day], but `TrackedDayDataSource` files a non-midnight value under
  /// its logical day. Before #1382 the Diary opened on a raw
  /// `DateTime.now()`, so before a 04:00 boundary the card paired the
  /// previous day's totals and goal with the selected day's entries, and
  /// deleting or editing one changed the previous day's row.
  static DateTime _dateLabel(DateTime day) =>
      DateTime(day.year, day.month, day.day);

  Future<void> _tryLoadCalendarDay(
    DateTime day,
    Emitter<CalendarDayState> emit,
  ) async {
    final load = ++_latestLoad;
    try {
      await _loadCalendarDay(day, load, emit);
    } catch (error, stackTrace) {
      Logger(
        'CalendarDayBloc',
      ).severe('Loading a Diary day failed', error, stackTrace);
      // Caught here, it no longer reaches crash reports on its own.
      Sentry.captureException(error, stackTrace: stackTrace);
      if (load == _latestLoad) emit(CalendarDayFailed());
    }
  }

  Future<void> _loadCalendarDay(
    DateTime day,
    int load,
    Emitter<CalendarDayState> emit,
  ) async {
    final loadedOn = ProfileStamp.now();
    // #139: when the user has a configured day-start offset, the
    // intake/activity queries need to know about it so entries logged
    // before the boundary roll into the previous day's column. The
    // follow-up to #139 adds a minutes companion that travels alongside
    // the hours value through the same call chain.
    final config = await _getConfigUsecase.getConfig();
    final dayStartOffsetHours = config.dayStartOffsetHours;
    final dayStartOffsetMinutes = config.dayStartOffsetMinutes;

    final userActivities = await _getUserActivityUsecase.getUserActivityByDay(
      day,
      dayStartOffsetHours: dayStartOffsetHours,
      dayStartOffsetMinutes: dayStartOffsetMinutes,
    );

    final breakfastIntakeList = await _getIntakeUsecase.getBreakfastIntakeByDay(
      day,
      dayStartOffsetHours: dayStartOffsetHours,
      dayStartOffsetMinutes: dayStartOffsetMinutes,
    );

    final lunchIntakeList = await _getIntakeUsecase.getLunchIntakeByDay(
      day,
      dayStartOffsetHours: dayStartOffsetHours,
      dayStartOffsetMinutes: dayStartOffsetMinutes,
    );
    final dinnerIntakeList = await _getIntakeUsecase.getDinnerIntakeByDay(
      day,
      dayStartOffsetHours: dayStartOffsetHours,
      dayStartOffsetMinutes: dayStartOffsetMinutes,
    );
    final snackIntakeList = await _getIntakeUsecase.getSnackIntakeByDay(
      day,
      dayStartOffsetHours: dayStartOffsetHours,
      dayStartOffsetMinutes: dayStartOffsetMinutes,
    );

    final extraMealIntakes = await _getIntakeUsecase.getExtraMealIntakesByDay(
      day,
      dayStartOffsetHours: dayStartOffsetHours,
      dayStartOffsetMinutes: dayStartOffsetMinutes,
    );

    final trackedDayEntity = await _getTrackedDayUsecase.getTrackedDay(day);
    final configData = await _getConfigUsecase.getConfig();

    // #150: only surface per-meal targets when this calendar day has a
    // tracked daily kcal goal — otherwise the share has nothing to divide
    // and "0 / 0 kcal" reads as broken rather than helpful.
    final dailyKcalGoal = trackedDayEntity?.calorieGoal ?? 0;
    final breakfastKcalTarget = dailyKcalGoal > 0
        ? configData.targetKcalForMeal(
            ConfigEntity.mealKeyBreakfast,
            dailyKcalGoal,
          )
        : 0.0;
    final lunchKcalTarget = dailyKcalGoal > 0
        ? configData.targetKcalForMeal(ConfigEntity.mealKeyLunch, dailyKcalGoal)
        : 0.0;
    final dinnerKcalTarget = dailyKcalGoal > 0
        ? configData.targetKcalForMeal(
            ConfigEntity.mealKeyDinner,
            dailyKcalGoal,
          )
        : 0.0;
    final snackKcalTarget = dailyKcalGoal > 0
        ? configData.targetKcalForMeal(ConfigEntity.mealKeySnack, dailyKcalGoal)
        : 0.0;

    // Events run concurrently, so a load for a day the Diary has since
    // left can finish last: a Refresh of the old day racing the Load of
    // the new "today" after a day-boundary change (#1360), or two quick
    // taps on the calendar. Only the day last asked for may be shown, and
    // of two loads of one day only the later.
    if (load != _latestLoad) return;

    _loadedOn = loadedOn;
    emit(
      CalendarDayLoaded(
        trackedDayEntity,
        userActivities,
        breakfastIntakeList,
        lunchIntakeList,
        dinnerIntakeList,
        snackIntakeList,
        breakfastKcalTarget,
        lunchKcalTarget,
        dinnerKcalTarget,
        snackKcalTarget,
        configData.mealKcalSharesPct[ConfigEntity.mealKeyBreakfast] ?? 0,
        configData.mealKcalSharesPct[ConfigEntity.mealKeyLunch] ?? 0,
        configData.mealKcalSharesPct[ConfigEntity.mealKeyDinner] ?? 0,
        configData.mealKcalSharesPct[ConfigEntity.mealKeySnack] ?? 0,
        diarySortPreferences: config.diarySortPreferences,
        extraMeals: ExtraMealSection.build(
          configured: config.extraMeals,
          dayIntakes: extraMealIntakes,
        ),
        meals: config.meals,
      ),
    );
  }

  /// Persist the user's sort choice for a single meal section. The diary
  /// reads the updated map back on the next `LoadCalendarDayEvent` (which
  /// fires after the user navigates away and returns), so we don't need to
  /// re-emit here — the widget keeps its own optimistic copy in the
  /// meantime.
  Future<void> setDiarySortPreference(String mealKey, int sortIndex) async {
    await _addConfigUsecase.setDiarySortPreference(mealKey, sortIndex);
  }

  // The writes below complete with false when a profile switch overtook them
  // and nothing was changed, so the caller does not report them as done.

  Future<bool> deleteIntakeItem(
    BuildContext context,
    IntakeEntity intakeEntity,
    DateTime day,
  ) async {
    if (!showsActiveProfile) return false;
    day = _dateLabel(day);
    // The entry and its row together (#1317).
    final stored = await _changeEntry(intakeId: intakeEntity.id, day, () async {
      await _deleteIntakeUsecase.deleteIntake(intakeEntity);
      await _addTrackedDayUsecase.removeDayCaloriesTracked(
        day,
        intakeEntity.totalKcal,
      );
      await _addTrackedDayUsecase.removeDayMacrosTracked(
        day,
        carbsTracked: intakeEntity.totalCarbsGram,
        fatTracked: intakeEntity.totalFatsGram,
        proteinTracked: intakeEntity.totalProteinsGram,
      );
      return true;
    });
    return stored ?? false;
  }

  /// Deletes a meal section as one step: see [DeleteIntakesUsecase]. Its
  /// [intakes] are all listed on [day], and [startedOn] is their profile.
  Future<bool> deleteSection(
    List<IntakeEntity> intakes,
    DateTime day, {
    required ProfileStamp startedOn,
  }) async {
    if (!showsActiveProfile) return false;
    day = _dateLabel(day);
    final stored = await withTrackedDayLockOnProfile(() async {
      await _deleteIntakesUsecase!.deleteIntakes(intakes, day);
      return true;
    }, startedOn: startedOn);
    return stored ?? false;
  }

  /// Deletes [intakes], all listed on [day], and returns how many this
  /// deleted and how many are still there (#546).
  ///
  /// One entry that cannot be deleted does not keep the others, and only
  /// what this deleted is taken off the day's totals. An entry that was
  /// already gone, say with its saved meal, was taken off back then and
  /// counts as neither.
  Future<({int deleted, int left})> deleteIntakeItems(
    List<IntakeEntity> intakes,
    DateTime day,
  ) async {
    if (!showsActiveProfile) return (deleted: 0, left: intakes.length);
    day = _dateLabel(day);
    // All entries and their row together (#1317).
    final result = await withTrackedDayLockOnProfile(() async {
      Future<bool> isStored(IntakeEntity intake) async =>
          await _getIntakeUsecase.getIntakeById(intake.id) != null;
      final stored = [
        for (final intake in intakes)
          if (await isStored(intake)) intake,
      ];
      for (final intake in stored) {
        try {
          await _deleteIntakeUsecase.deleteIntake(intake);
        } catch (e, stackTrace) {
          _log.severe('Could not delete an entry', e, stackTrace);
        }
      }
      // Asked of the store and not of the calls above: copies of an entry
      // share an id (#1357) and go together with the first of them.
      final deleted = [
        for (final intake in stored)
          if (!await isStored(intake)) intake,
      ];
      final result = (
        deleted: deleted.length,
        left: stored.length - deleted.length,
      );
      if (deleted.isEmpty) return result;

      // A value that is not a number would spoil the row for good (#1254).
      double sumOf(double Function(IntakeEntity) figureOf) => deleted
          .map(figureOf)
          .where((figure) => figure.isFinite)
          .fold(0, (sum, figure) => sum + figure);
      try {
        await _addTrackedDayUsecase.removeDayCaloriesTracked(
          day,
          sumOf((intake) => intake.totalKcal),
        );
        await _addTrackedDayUsecase.removeDayMacrosTracked(
          day,
          carbsTracked: sumOf((intake) => intake.totalCarbsGram),
          fatTracked: sumOf((intake) => intake.totalFatsGram),
          proteinTracked: sumOf((intake) => intake.totalProteinsGram),
        );
      } catch (e, stackTrace) {
        // The entries are gone all the same, so that is what to report. The
        // Diary adds up the entries itself, and the row is brought in line
        // with them the next time the profile opens.
        _log.severe('Could not lower the totals of a day', e, stackTrace);
      }
      return result;
    });
    return result ?? (deleted: 0, left: intakes.length);
  }

  /// Applies [fields] — `amount`, `unit`, `dateTime` — to the entry listed
  /// under [day] and keeps the day totals in step. `movedTo` is the day the
  /// edit moved the entry to, or null when it stayed on [day]; `stored` is
  /// false when a profile switch overtook it and nothing was changed.
  Future<({bool stored, DateTime? movedTo})> updateIntakeItem(
    String intakeId,
    Map<String, dynamic> fields,
    DateTime day,
  ) async {
    assert(
      _moveIntakeTotals != null || !fields.containsKey('dateTime'),
      'Without it, the totals stay on the day the entry left',
    );
    if (!showsActiveProfile) return (stored: false, movedTo: null);
    day = _dateLabel(day);
    // The entry and its row together (#1317).
    final result = await _changeEntry(intakeId: intakeId, day, () async {
      final oldIntake = await _getIntakeUsecase.getIntakeById(intakeId);
      assert(oldIntake != null);
      final newIntake = await _updateIntakeUsecase.updateIntake(
        intakeId,
        fields,
      );
      assert(newIntake != null);
      final movedTo = await _moveIntakeTotals?.dayMovedTo(
        oldIntake!,
        newIntake!,
      );
      if (movedTo != null) {
        // A new date or time lists the entry under another day: its
        // totals leave this day's row for that day's.
        await _moveIntakeTotals!.move(
          fromDay: day,
          before: oldIntake!,
          after: newIntake!,
        );
      } else if (oldIntake!.amount > newIntake!.amount) {
        await _addTrackedDayUsecase.removeDayCaloriesTracked(
          day,
          oldIntake.totalKcal - newIntake.totalKcal,
        );
        await _addTrackedDayUsecase.removeDayMacrosTracked(
          day,
          carbsTracked: oldIntake.totalCarbsGram - newIntake.totalCarbsGram,
          fatTracked: oldIntake.totalFatsGram - newIntake.totalFatsGram,
          proteinTracked:
              oldIntake.totalProteinsGram - newIntake.totalProteinsGram,
        );
      } else if (newIntake.amount > oldIntake.amount) {
        await _addTrackedDayUsecase.addDayCaloriesTracked(
          day,
          newIntake.totalKcal - oldIntake.totalKcal,
        );
        await _addTrackedDayUsecase.addDayMacrosTracked(
          day,
          carbsTracked: newIntake.totalCarbsGram - oldIntake.totalCarbsGram,
          fatTracked: newIntake.totalFatsGram - oldIntake.totalFatsGram,
          proteinTracked:
              newIntake.totalProteinsGram - oldIntake.totalProteinsGram,
        );
      }
      return (stored: true, movedTo: movedTo);
    });
    return result ?? (stored: false, movedTo: null);
  }

  Future<bool> deleteUserActivityItem(
    BuildContext context,
    UserActivityEntity activityEntity,
    DateTime day,
  ) async {
    if (!showsActiveProfile) return false;
    day = _dateLabel(day);
    // The entry and its goal together (#1317).
    final stored = await _changeEntry(
      activityId: activityEntity.id,
      day,
      () async {
        final deleted = await _deleteUserActivityUsecase.deleteUserActivity(
          activityEntity,
        );
        if (deleted == null) return true;
        await _addTrackedDayUsecase.reduceDayCalorieGoal(
          day,
          deleted.burnedKcal,
        );

        await _addTrackedDayUsecase.addDayActivityMacroGoals(
          day,
          -deleted.burnedKcal,
        );
        return true;
      },
    );
    _updateDiaryPage(day);
    return stored ?? false;
  }

  Future<bool> updateUserActivityItem(
    UserActivityEntity activityEntity,
    double newDuration,
    DateTime day,
  ) async {
    if (!showsActiveProfile) return false;
    day = _dateLabel(day);
    // The entry and its goal together (#1317).
    final stored = await _changeEntry(
      activityId: activityEntity.id,
      day,
      () async {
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
          await _addTrackedDayUsecase.increaseDayCalorieGoal(day, kcalDiff);
          await _addTrackedDayUsecase.addDayActivityMacroGoals(day, kcalDiff);
        } else if (kcalDiff < 0) {
          await _addTrackedDayUsecase.reduceDayCalorieGoal(day, kcalDiff.abs());
          await _addTrackedDayUsecase.addDayActivityMacroGoals(day, kcalDiff);
        }
        return true;
      },
    );
    return stored ?? false;
  }

  /// Runs [change], which writes one entry and its share of [day], under the
  /// tracked-day lock. When it fails, neither is left changed. Returns null
  /// when a profile switch overtook it.
  Future<T?> _changeEntry<T>(
    DateTime day,
    Future<T> Function() change, {
    String? intakeId,
    String? activityId,
  }) => withTrackedDayLockOnProfile(
    () => _addTrackedDayUsecase.changeEntryOnDay(
      day,
      change,
      intakeId: intakeId,
      activityId: activityId,
    ),
  );

  Future<void> _updateDiaryPage(DateTime day) async {
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(LoadCalendarDayEvent(day));
  }
}
