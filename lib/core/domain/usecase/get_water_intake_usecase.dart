import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';

/// Reads water intake entries grouped by the configured logical day so the
/// home chip and any future graph view both see the same boundary as the
/// rest of the diary (#139).
class GetWaterIntakeUsecase {
  final WaterIntakeRepository _waterIntakeRepository;

  GetWaterIntakeUsecase(this._waterIntakeRepository);

  /// The entries of one logical day, in the order they were logged.
  Future<List<WaterIntakeEntity>> getEntriesForDay(
    DateTime logicalDayStart, {
    required int dayStartOffsetTotalMinutes,
  }) async {
    final day = logicalDayStart;
    // Every entry the boundary could file here, then the rule that decides
    // "today": a window of elapsed hours misses it when the clocks change.
    // A day wider at each end, as a clock the current zone skips comes back
    // in UTC (LoggedTime.localWallClock), hours off the same local time.
    final nearby = await _waterIntakeRepository.getEntriesInRange(
      DateTime(day.year, day.month, day.day - 1),
      DateTime(day.year, day.month, day.day + 3),
    );
    return nearby
        .where(
          (entry) => DayBoundaryCalc.isMomentInLogicalDayMinutes(
            day,
            entry.dateTime,
            dayStartOffsetTotalMinutes,
            clockReading: true,
          ),
        )
        .toList();
  }

  Future<List<WaterIntakeEntity>> getTodayEntries({
    required int dayStartOffsetTotalMinutes,
  }) async {
    final logicalToday = DayBoundaryCalc.currentLogicalDayMinutes(
      dayStartOffsetTotalMinutes,
    );
    return getEntriesForDay(
      logicalToday,
      dayStartOffsetTotalMinutes: dayStartOffsetTotalMinutes,
    );
  }

  Future<List<WaterIntakeEntity>> getAllEntries() async {
    return _waterIntakeRepository.getAllEntries();
  }
}
