import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/box_put_back.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/nutrient_goal_keys.dart';
import 'package:opennutritracker/core/utils/calc/activity_macro_calc.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

class TrackedDayDataSource {
  final log = Logger('TrackedDayDataSource');
  final HiveDBProvider _db;

  TrackedDayDataSource(this._db);

  Box<TrackedDayDBO> get _trackedDayBox => _db.trackedDayBox;

  /// The diary day whose row [day] names (#1317).
  ///
  /// Callers hand this source either a day label — a Diary cell, or
  /// HomeBloc's resolved logical day — or a moment: an entry's own
  /// timestamp, or a raw `DateTime.now()` from Home. A moment has to land
  /// on the row of the day the Diary lists an entry stamped with it
  /// under, or with a day-start boundary configured an entry logged at
  /// 02:00 is listed on one day while its row is created on the next, and
  /// the Diary reports "Nothing added" beside it. Labels pass through
  /// unchanged, so the boundary is only read for a moment.
  Future<DateTime> _diaryDayOf(DateTime day) async {
    if (DayBoundaryCalc.isDayLabel(day)) return day;
    final config = ConfigEntity.fromConfigDBO(
      await ConfigDataSource(_db).getConfig(),
    );
    return DayBoundaryCalc.dayLabelOf(day, config.dayStartOffsetTotalMinutes);
  }

  /// Whether macro goals written now are gram goals (#642). Read without a
  /// yield, so it can go between a check and the write it guards.
  bool _macroGoalsInGramsNow() =>
      ConfigEntity.fromConfigDBO(
        ConfigDataSource(_db).getConfigNow(),
      ).macroGramGoals !=
      null;

  /// What a row of [day] records about a calorie goal written now: true when
  /// it is made from active energy (#1756), else null. Read without a yield,
  /// like [_macroGoalsInGramsNow], and by the rule `GetKcalGoalUsecase` makes
  /// the goal with.
  bool? _goalFromActiveEnergyNow(DateTime day) =>
      ConfigEntity.fromConfigDBO(
        ConfigDataSource(_db).getConfigNow(),
      ).isGoalFromActiveEnergyOn(day)
      ? true
      : null;

  /// The weight goal of the profile these rows belong to (#548). A row gets
  /// it whenever it gets a calorie goal computed from the profile, so the day
  /// is rated by the goal it was tracked under, also after the goal changes.
  UserWeightGoalDBO? get _currentWeightGoal =>
      UserDataSource(_db).userDataOrNull?.effectiveGoal;

  /// The nutrient goals the user has set for this source's profile, the
  /// ones a newly created day starts with (#1316). Read without a yield,
  /// so a caller can stamp them and write the row in one step.
  Map<String, double> userNutrientGoalsNow() => NutrientGoalKeys.sanitise(
    ConfigDataSource(_db).getConfigNow().userNutrientGoals,
  );

  /// Writes [trackedDayDBO] with the current goals, and records the mode its
  /// macro goals were set in.
  Future<void> saveTrackedDay(TrackedDayDBO trackedDayDBO) async {
    log.fine('Updating tracked day in db');
    // Stored as the label too: the Diary calendar keys its map by `day`.
    trackedDayDBO.day = await _diaryDayOf(trackedDayDBO.day);
    trackedDayDBO.macroGoalsInGrams = _macroGoalsInGramsNow();
    trackedDayDBO.goalFromActiveEnergy = _goalFromActiveEnergyNow(
      trackedDayDBO.day,
    );
    trackedDayDBO.weightGoal ??= _currentWeightGoal;
    await _trackedDayBox.put(trackedDayDBO.day.toParsedDay(), trackedDayDBO);
  }

  /// Replaces the rows of the given days. Each row keeps the macro-goal mode
  /// it came with (#642). A row without a weight goal, as in a CSV file or a
  /// backup from an older build, keeps the one stored for its day, so
  /// importing it does not change how that day is rated (#548).
  Future<void> saveAllTrackedDays(List<TrackedDayDBO> trackedDayDBOList) async {
    log.fine('Updating tracked days in db');
    for (final trackedDayDBO in trackedDayDBOList) {
      trackedDayDBO.weightGoal ??= _trackedDayBox
          .get(trackedDayDBO.day.toParsedDay())
          ?.weightGoal;
    }
    await _trackedDayBox.putAll({
      for (var trackedDayDBO in trackedDayDBOList)
        trackedDayDBO.day.toParsedDay(): trackedDayDBO,
    });
  }

  /// Writes [trackedDayDBO] only when its day has no row yet, and reports
  /// whether it wrote one. An existing row is never replaced, so totals
  /// another writer has already added to it survive (#1373).
  ///
  /// Nothing is awaited between the check and the put, and Hive enters the
  /// new row in its in-memory keystore before `put` first awaits, so no
  /// other writer on this isolate can create the same day in between. A
  /// caller that checks with [hasTrackedDay] first and then calls
  /// [saveTrackedDay] has no such guarantee: the day can be created in the
  /// gap, and the put would then reset it to zero.
  ///
  /// Keyed like [saveTrackedDay], by the day the Diary lists the entry
  /// under (#1317). That lookup awaits the config, so it runs before the
  /// check, not between it and the put.
  Future<bool> saveTrackedDayIfAbsent(TrackedDayDBO trackedDayDBO) async {
    trackedDayDBO.day = await _diaryDayOf(trackedDayDBO.day);
    final key = trackedDayDBO.day.toParsedDay();
    if (_trackedDayBox.containsKey(key)) return false;
    log.fine('Creating tracked day in db');
    trackedDayDBO.macroGoalsInGrams = _macroGoalsInGramsNow();
    trackedDayDBO.goalFromActiveEnergy = _goalFromActiveEnergyNow(
      trackedDayDBO.day,
    );
    trackedDayDBO.weightGoal ??= _currentWeightGoal;
    await _trackedDayBox.put(key, trackedDayDBO);
    return true;
  }

  Future<List<TrackedDayDBO>> getAllTrackedDays() async {
    return _trackedDayBox.values.toList();
  }

  Future<TrackedDayDBO?> getTrackedDay(DateTime day) async {
    return _trackedDayBox.get((await _diaryDayOf(day)).toParsedDay());
  }

  /// The rows of the days from [start] to [end], both included.
  ///
  /// Only the calendar dates count, not the instants: a row created from a
  /// Diary cell holds a UTC midnight, which west of UTC is the evening
  /// before in local time and fell out of a range starting on its own day.
  Future<List<TrackedDayDBO>> getTrackedDaysInRange(
    DateTime start,
    DateTime end,
  ) async {
    List<TrackedDayDBO> trackedDays = _trackedDayBox.values
        .where(
          (trackedDay) =>
              CalendarDayCalc.daysBetween(start, trackedDay.calendarDay) >= 0 &&
              CalendarDayCalc.daysBetween(trackedDay.calendarDay, end) >= 0,
        )
        .toList();
    return trackedDays;
  }

  Future<bool> hasTrackedDay(DateTime day) async =>
      await getTrackedDay(day) != null;

  /// Runs [change], which writes the food [intakeId] or the activity
  /// [activityId] and its share of [day], as one step: when any of it fails,
  /// the entry and the goals and totals of [day] are put back as they were.
  /// See [BoxPutBack.putBackOnFailure].
  Future<T> changeEntryOnDay<T>(
    DateTime day,
    Future<T> Function() change, {
    String? intakeId,
    String? activityId,
  }) async {
    final row = await getTrackedDay(day);
    Future<T> changeDay() => _trackedDayBox.putBackOnFailure(
      change,
      where: (dbo) => identical(dbo, row),
      remember: _goalsAndTotalsOf,
    );
    Future<T> changeActivity() => activityId == null
        ? changeDay()
        : UserActivityDataSource(_db).putBackOnFailure(activityId, changeDay);
    return intakeId == null
        ? changeActivity()
        : IntakeDataSource(_db).putBackOnFailure(intakeId, changeActivity);
  }

  /// Returns what gives [row] the goals and totals back that it has now.
  static void Function() _goalsAndTotalsOf(TrackedDayDBO row) {
    final TrackedDayDBO(
      :calorieGoal,
      :caloriesTracked,
      :carbsGoal,
      :carbsTracked,
      :fatGoal,
      :fatTracked,
      :proteinGoal,
      :proteinTracked,
      :goalFromActiveEnergy,
    ) = row;
    return () => row
      ..calorieGoal = calorieGoal
      ..caloriesTracked = caloriesTracked
      ..carbsGoal = carbsGoal
      ..carbsTracked = carbsTracked
      ..fatGoal = fatGoal
      ..fatTracked = fatTracked
      ..proteinGoal = proteinGoal
      ..proteinTracked = proteinTracked
      ..goalFromActiveEnergy = goalFromActiveEnergy;
  }

  Future<void> updateDayCalorieGoal(DateTime day, double calorieGoal) async {
    log.fine('Updating tracked day total calories');
    final updateDay = await getTrackedDay(day);

    if (updateDay != null) {
      updateDay
        ..calorieGoal = calorieGoal
        ..goalFromActiveEnergy = _goalFromActiveEnergyNow(updateDay.calendarDay)
        ..weightGoal = _currentWeightGoal ?? updateDay.weightGoal;
      await updateDay.save();
    }
  }

  // These two and [addDayActivityMacroGoals] add burned energy to a goal. A
  // row without one (`hasNoGoal`) stays without one: the burned energy alone
  // is not a goal. One made from active energy has it already (#1756).
  Future<void> increaseDayCalorieGoal(DateTime day, double amount) async {
    log.fine('Increasing tracked day total calories');
    final updateDay = await getTrackedDay(day);

    if (updateDay != null && updateDay.goalMovesWithActivities) {
      updateDay.calorieGoal += amount;
      await updateDay.save();
    }
  }

  Future<void> reduceDayCalorieGoal(DateTime day, double amount) async {
    log.fine('Reducing tracked day total calories');
    final updateDay = await getTrackedDay(day);

    if (updateDay != null && updateDay.goalMovesWithActivities) {
      updateDay.calorieGoal -= amount;
      await updateDay.save();
    }
  }

  Future<void> addDayCaloriesTracked(DateTime day, double addCalories) async {
    log.fine('Adding new tracked day calories');
    final updateDay = await getTrackedDay(day);

    if (updateDay != null) {
      updateDay.caloriesTracked += addCalories;
      await updateDay.save();
    }
  }

  Future<void> decreaseDayCaloriesTracked(
    DateTime day,
    double addCalories,
  ) async {
    log.fine('Decreasing tracked day calories');
    final updateDay = await getTrackedDay(day);

    if (updateDay != null) {
      updateDay.caloriesTracked -= addCalories;
      await updateDay.save();
    }
  }

  /// With a [calorieGoal], all goals are stored in one write, so a failure
  /// cannot leave the calorie goal apart from the macros made from it.
  Future<void> updateDayMacroGoals(
    DateTime day, {
    double? calorieGoal,
    double? carbsGoal,
    double? fatGoal,
    double? proteinGoal,
  }) async {
    log.fine('Updating tracked day macro goals');

    final updateDay = await getTrackedDay(day);

    if (updateDay != null) {
      if (calorieGoal != null) {
        updateDay
          ..calorieGoal = calorieGoal
          ..goalFromActiveEnergy = _goalFromActiveEnergyNow(
            updateDay.calendarDay,
          )
          ..weightGoal = _currentWeightGoal ?? updateDay.weightGoal;
      }
      if (carbsGoal != null) {
        updateDay.carbsGoal = carbsGoal;
      }
      if (fatGoal != null) {
        updateDay.fatGoal = fatGoal;
      }
      if (proteinGoal != null) {
        updateDay.proteinGoal = proteinGoal;
      }
      updateDay.macroGoalsInGrams = _macroGoalsInGramsNow();
      await updateDay.save();
    }
  }

  /// Puts the macro goals of [day] back to what they were before a write that
  /// failed. Unlike [updateDayMacroGoals], a goal that was unset is unset
  /// again, and the day keeps the mode its goals were set in (#642).
  Future<void> restoreDayMacroGoals(
    DateTime day, {
    required double? carbsGoal,
    required double? fatGoal,
    required double? proteinGoal,
    required bool? inGrams,
  }) async {
    log.fine('Restoring tracked day macro goals');
    final row = await getTrackedDay(day);

    if (row != null) {
      row
        ..carbsGoal = carbsGoal
        ..fatGoal = fatGoal
        ..proteinGoal = proteinGoal
        ..macroGoalsInGrams = inGrams;
      await row.save();
    }
  }

  /// Moves the macro goals of [day] along with an activity that burned
  /// [burnedKcal], down when negative. A day that holds a split keeps it, see
  /// [ActivityMacroCalc.move]; call it after the calorie goal was moved.
  ///
  /// Goes by the mode the row's goals were set in, not the current setting
  /// (#642): gram goals do not move with activities, and an activity that
  /// never raised a day's gram goals must not lower them once the user is
  /// back on percentages.
  Future<void> addDayActivityMacroGoals(DateTime day, double burnedKcal) async {
    log.fine('Moving tracked day macro goals with an activity');
    final updateDay = await getTrackedDay(day);
    if (updateDay == null ||
        !updateDay.goalMovesWithActivities ||
        updateDay.macroGoalsInGrams == true) {
      return;
    }
    final goals = ActivityMacroCalc.move(
      (
        carbs: updateDay.carbsGoal ?? 0,
        fat: updateDay.fatGoal ?? 0,
        protein: updateDay.proteinGoal ?? 0,
      ),
      kcalAfter: updateDay.calorieGoal,
      burnedKcal: burnedKcal,
    );
    updateDay
      ..carbsGoal = goals.carbs
      ..fatGoal = goals.fat
      ..proteinGoal = goals.protein;
    await updateDay.save();
  }

  Future<void> addDayMacroTracked(
    DateTime day, {
    double? carbsAmount,
    double? fatAmount,
    double? proteinAmount,
  }) async {
    log.fine('Adding new tracked day macro');
    final updateDay = await getTrackedDay(day);

    if (updateDay != null) {
      if (carbsAmount != null) {
        updateDay.carbsTracked = (updateDay.carbsTracked ?? 0) + carbsAmount;
      }
      if (fatAmount != null) {
        updateDay.fatTracked = (updateDay.fatTracked ?? 0) + fatAmount;
      }
      if (proteinAmount != null) {
        updateDay.proteinTracked =
            (updateDay.proteinTracked ?? 0) + proteinAmount;
      }
      await updateDay.save();
    }
  }

  Future<void> removeDayMacroTracked(
    DateTime day, {
    double? carbsAmount,
    double? fatAmount,
    double? proteinAmount,
  }) async {
    log.fine('Removing tracked day macro');
    final updateDay = await getTrackedDay(day);

    if (updateDay != null) {
      if (carbsAmount != null) {
        updateDay.carbsTracked = (updateDay.carbsTracked ?? 0) - carbsAmount;
      }
      if (fatAmount != null) {
        updateDay.fatTracked = (updateDay.fatTracked ?? 0) - fatAmount;
      }
      if (proteinAmount != null) {
        updateDay.proteinTracked =
            (updateDay.proteinTracked ?? 0) - proteinAmount;
      }
      await updateDay.save();
    }
  }

  // #173 (+follow-up): update the user-configured per-nutrient goal
  // columns for the given day. Each value is optional — pass null to
  // leave that column untouched. The receiving columns themselves
  // remain nullable on disk, with null meaning "no override, use the
  // default reference". Units follow the convention documented on
  // TrackedDayDBO: g for fibre/satFat/sugars; mg for sodium, calcium,
  // iron, potassium, magnesium, B12; µg for vitamin D.
  //
  // [clearAll] (#1349): by default null means "leave this column
  // untouched" — needed for callers that only ever send a partial
  // delta. A caller that always holds a *complete* snapshot of every
  // field (e.g. a form screen that loads all ten values up front) has
  // no way to express "write null here" with that contract — Reset +
  // Save could never actually clear a custom goal back to the
  // default. When true, every argument is written verbatim, nulls
  // included, bypassing the per-field null-skip below.
  Future<void> updateDayNutrientGoals(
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
    log.fine('Updating tracked day nutrient goals');
    final updateDay = await getTrackedDay(day);
    if (updateDay != null) {
      if (clearAll) {
        updateDay.fibreGoal = fibreGoal;
        updateDay.satFatGoal = satFatGoal;
        updateDay.sugarsGoal = sugarsGoal;
        updateDay.sodiumGoal = sodiumGoal;
        updateDay.calciumGoal = calciumGoal;
        updateDay.ironGoal = ironGoal;
        updateDay.potassiumGoal = potassiumGoal;
        updateDay.vitaminDGoal = vitaminDGoal;
        updateDay.vitaminB12Goal = vitaminB12Goal;
        updateDay.magnesiumGoal = magnesiumGoal;
        await updateDay.save();
        return;
      }
      if (fibreGoal != null) {
        updateDay.fibreGoal = fibreGoal;
      }
      if (satFatGoal != null) {
        updateDay.satFatGoal = satFatGoal;
      }
      if (sugarsGoal != null) {
        updateDay.sugarsGoal = sugarsGoal;
      }
      if (sodiumGoal != null) {
        updateDay.sodiumGoal = sodiumGoal;
      }
      if (calciumGoal != null) {
        updateDay.calciumGoal = calciumGoal;
      }
      if (ironGoal != null) {
        updateDay.ironGoal = ironGoal;
      }
      if (potassiumGoal != null) {
        updateDay.potassiumGoal = potassiumGoal;
      }
      if (vitaminDGoal != null) {
        updateDay.vitaminDGoal = vitaminDGoal;
      }
      if (vitaminB12Goal != null) {
        updateDay.vitaminB12Goal = vitaminB12Goal;
      }
      if (magnesiumGoal != null) {
        updateDay.magnesiumGoal = magnesiumGoal;
      }
      await updateDay.save();
    }
  }

  Future<void> reconcileCaloriesAndMacrosTracked(
    DateTime day,
    double calories,
    double carbs,
    double fat,
    double protein,
  ) async {
    log.fine('Reconciling tracked day calories and macros from actual intakes');
    final updateDay = await getTrackedDay(day);
    if (updateDay != null) {
      updateDay.caloriesTracked = calories;
      updateDay.carbsTracked = carbs;
      updateDay.fatTracked = fat;
      updateDay.proteinTracked = protein;
      await updateDay.save();
    }
  }
}
