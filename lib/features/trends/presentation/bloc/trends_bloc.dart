import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/logged_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/trends_chart.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_trackers_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_logged_days_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/trends/domain/entity/nutrient_day_entity.dart';
import 'package:opennutritracker/features/trends/domain/entity/trends_nutrient.dart';
import 'package:opennutritracker/features/trends/domain/usecase/get_nutrient_days_usecase.dart';

part 'trends_event.dart';
part 'trends_state.dart';

class TrendsBloc extends Bloc<TrendsEvent, TrendsState> {
  static final _log = Logger('TrendsBloc');

  final GetTrackedDayUsecase _getTrackedDayUsecase;
  final GetWeightLogUsecase _getWeightLogUsecase;
  final GetUserUsecase _getUserUsecase;
  final GetConfigUsecase _getConfigUsecase;
  final GetWaterIntakeUsecase _getWaterIntakeUsecase;
  // Optional only so that tests which build the bloc without it, here and in
  // open pull requests, keep compiling. Without it the nutrient chart is not
  // shown; the app always passes it.
  final GetNutrientDaysUsecase? _getNutrientDaysUsecase;
  // Optional only so that tests which build the bloc without it, here and in
  // open pull requests, keep compiling. Without it the period total is not
  // shown; the app always passes it.
  final GetLoggedDaysUsecase? _getLoggedDaysUsecase;

  /// Null only in tests that do not look at body fat.
  final GetBodyFatLogUsecase? _getBodyFatLogUsecase;

  /// Null only in tests that do not look at custom trackers.
  final GetCustomTrackersUsecase? _getCustomTrackersUsecase;

  /// The profile the last loaded state was read from.
  ProfileStamp? _loadedOn;

  /// Whether a loaded state is from before a profile switch. This bloc
  /// outlives the switch, so it holds that state until the next load answers.
  bool get isOfPreviousProfile => !(_loadedOn?.isCurrent ?? true);

  /// The range of the last [LoadTrendsEvent], so a [RefreshTrendsEvent]
  /// keeps the chip the user picked. Null until the page first loads.
  int? _rangeDays;

  /// Counts the loads, which run side by side: only the latest may show its
  /// result, or a slow "All" would replace the range picked after it.
  int _latestLoad = 0;

  TrendsBloc(
    this._getTrackedDayUsecase,
    this._getWeightLogUsecase,
    this._getUserUsecase,
    this._getConfigUsecase,
    this._getWaterIntakeUsecase, {
    GetBodyFatLogUsecase? getBodyFatLogUsecase,
    GetNutrientDaysUsecase? getNutrientDaysUsecase,
    GetLoggedDaysUsecase? getLoggedDaysUsecase,
    GetCustomTrackersUsecase? getCustomTrackersUsecase,
  }) : _getBodyFatLogUsecase = getBodyFatLogUsecase,
       _getNutrientDaysUsecase = getNutrientDaysUsecase,
       _getLoggedDaysUsecase = getLoggedDaysUsecase,
       _getCustomTrackersUsecase = getCustomTrackersUsecase,
       super(const TrendsInitial()) {
    on<RefreshTrendsEvent>((event, emit) {
      final rangeDays = _rangeDays;
      if (rangeDays != null) add(LoadTrendsEvent(rangeDays: rangeDays));
    });

    on<LoadTrendsEvent>((event, emit) async {
      _rangeDays = event.rangeDays;
      final load = ++_latestLoad;
      emit(const TrendsLoading());
      try {
        final startedOn = ProfileStamp.now();
        // Every window ends on the Diary's logical today, not the wall
        // clock's date: after midnight but before the configured day start
        // (#139) the Diary is still on yesterday, and so is this page.
        final config = await _getConfigUsecase.getConfig();
        final dayStartMinutes = config.dayStartOffsetTotalMinutes;
        final now = DayBoundaryCalc.currentLogicalDayMinutes(dayStartMinutes);
        final today = DateTime(now.year, now.month, now.day);
        // The range query includes both bounds and reads only their dates.
        final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);
        // rangeDays 0 is the "All" chip: pull a wide window and let the actual
        // span fall out of the earliest data point below.
        final isAll = event.rangeDays == 0;
        final fetchDays = isAll ? 3650 : event.rangeDays;
        final days = await _getTrackedDayUsecase.getTrackedDaysByRange(
          // Calendar days, not 24-hour spans, so a DST change inside the
          // window cannot shift its start by a day (#1207, #1224).
          CalendarDayCalc.addDays(today, -(fetchDays - 1)),
          endOfToday,
        );
        // The full weight history; the chart windows it for display. This
        // mirrors the weight-history screen, so a reading from weeks ago
        // still shows once the range is wide enough to include it.
        final weight = await _getWeightLogUsecase.getAllEntries();
        weight.sort((a, b) => a.date.compareTo(b.date));
        final bodyFat =
            await _getBodyFatLogUsecase?.getAllEntries() ??
            const <BodyFatLogEntity>[];
        // The 7 days before this week, for a week-over-week consistency delta.
        final priorWeek = await _getTrackedDayUsecase.getTrackedDaysByRange(
          CalendarDayCalc.addDays(today, -13),
          DateTime(now.year, now.month, now.day - 7, 23, 59, 59),
        );
        final user = await _getUserUsecase.getUserData();
        final nutrientDays = await _nutrientDays(dayStartMinutes);

        final loggedDays = await _getLoggedDaysUsecase?.getLoggedDays(
          dayStartMinutes,
        );

        // Water totalled per logical day, as Home counts it; the card fills
        // missing days with 0.
        final waterEntries = await _getWaterIntakeUsecase.getAllEntries();
        final waterByDay = <DateTime, int>{};
        for (final e in waterEntries) {
          final d = DayBoundaryCalc.logicalDayOfMinutes(
            e.dateTime,
            dayStartMinutes,
          );
          waterByDay[d] = (waterByDay[d] ?? 0) + e.amountMl;
        }

        final customTrackers =
            await _getCustomTrackersUsecase?.getDayCounts() ??
            const <CustomTrackerCountsEntity>[];

        // The streak counts on past the start of the window.
        final daysBeforeWindow =
            await _getTrackedDayUsecase.getTrackedDaysByRange(
          DateTime(1),
          DateTime(today.year, today.month, today.day - fetchDays, 23, 59, 59),
        );

        // The last read is done. A switch since the first one means these are
        // the previous profile's days, or a mix of both profiles'.
        if (!startedOn.isCurrent) return;
        _loadedOn = startedOn;

        // For a fixed chip the window is the chip; for "All" it stretches back
        // to exactly the earliest data point (days, weight, body fat, water,
        // custom trackers)
        // so the charts begin at the first entry rather than padding empty
        // days in front of it. A 2-day floor keeps a single entry renderable.
        int windowDays;
        if (!isAll) {
          windowDays = event.rangeDays;
        } else {
          DateTime? earliest;
          void consider(DateTime d) {
            if (earliest == null || d.isBefore(earliest!)) earliest = d;
          }
          for (final d in days) {
            consider(DateTime(d.day.year, d.day.month, d.day.day));
          }
          for (final w in weight) {
            consider(DateTime(w.date.year, w.date.month, w.date.day));
          }
          for (final b in bodyFat) {
            consider(b.day);
          }
          for (final k in waterByDay.keys) {
            consider(k);
          }
          for (final counts in customTrackers) {
            counts.countByDay.keys.map(DateTime.parse).forEach(consider);
          }
          // Calendar days, not elapsed 24-hour spans: across a spring-forward
          // `difference().inDays` comes out one short and the window would
          // start the day after the earliest entry (#1207).
          windowDays = earliest == null
              ? 30 // no data yet: a sensible empty-chart width
              : (CalendarDayCalc.daysBetween(earliest!, today) + 1).clamp(
                  2,
                  3650,
                );
        }

        if (load != _latestLoad) return;
        emit(TrendsLoaded(
          rangeDays: event.rangeDays,
          windowDays: windowDays,
          days: days,
          priorWeek: priorWeek,
          weight: weight,
          daysBeforeWindow: daysBeforeWindow,
          bodyFat: bodyFat,
          bodyWeightUnit: config.bodyWeightUnit,
          targetWeightKg: user.targetWeightKg,
          waterByDay: waterByDay,
          waterGoalMl: config.effectiveDailyWaterGoalMl(
            user.gender,
            caloriesProfile: user.caloriesProfile,
          ),
          usesImperialFoodUnits: config.usesImperialFoodUnits,
          loggedDays: loggedDays,
          dayStartMinutes: dayStartMinutes,
          chartOrder: config.trendsChartOrder,
          customTrackers: customTrackers,
          nutrientDays: nutrientDays,
          nutrients: _getNutrientDaysUsecase == null
              ? const []
              : TrendsNutrient.visible(
                  visibility: config.nutrientPanelVisibility,
                  showMicronutrients: config.showMicronutrients,
                ),
        ));
      } catch (e) {
        if (load != _latestLoad) return;
        emit(TrendsFailed(e.toString()));
      }
    });
  }

  /// Null when the entries cannot be read. Only the nutrient chart needs them,
  /// so the other cards still load.
  Future<Map<String, NutrientDayEntity>?> _nutrientDays(
    int dayStartMinutes,
  ) async {
    try {
      return await _getNutrientDaysUsecase?.getNutrientDays(dayStartMinutes);
    } catch (e, stackTrace) {
      _log.warning('Could not total the nutrients', e, stackTrace);
      return null;
    }
  }
}
