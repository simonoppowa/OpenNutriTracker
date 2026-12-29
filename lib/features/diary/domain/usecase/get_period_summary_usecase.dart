import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/day_range.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/diary/domain/entity/period_summary_entity.dart';

/// Sums the active profile's food for each day of a period (#694).
///
/// The figures are the ones the Diary shows for each day: the sum of the
/// entries listed on it, against the goal in that day's own row.
class GetPeriodSummaryUsecase {
  final IntakeRepository _intakeRepository;
  final TrackedDayRepository _trackedDayRepository;
  final ConfigRepository _configRepository;

  GetPeriodSummaryUsecase(
    this._intakeRepository,
    this._trackedDayRepository,
    this._configRepository,
  );

  // Under the lock, so a food saved or a profile switched meanwhile cannot
  // leave the entries and the goals from two different moments.
  Future<PeriodSummaryEntity> getSummary(DayRange range) =>
      withTrackedDayLock(() async {
        final config = await _configRepository.getConfig();

        final eaten = <String, PeriodFiguresEntity>{};
        for (final dbo in await _intakeRepository.getAllIntakesDBO()) {
          final key = DayBoundaryCalc.dayKeyOf(
            dbo.loggedWallClock,
            config.dayStartOffsetTotalMinutes,
          );
          if (!range.containsKey(key)) continue;
          eaten[key] =
              (eaten[key] ?? const PeriodFiguresEntity()) +
              _figuresOf(IntakeEntity.fromIntakeDBO(dbo));
        }

        final goals = <String, double>{};
        for (final dbo in await _trackedDayRepository.getAllTrackedDaysDBO()) {
          final goal = dbo.calorieGoal;
          if (goal.isFinite && goal > 0) {
            goals[dbo.calendarDay.toParsedDay()] = goal;
          }
        }

        return PeriodSummaryEntity(
          range: range,
          days: [
            for (final day in range.days)
              PeriodDayEntity(
                day: day,
                eaten: eaten[day.toParsedDay()],
                kcalGoal: goals[day.toParsedDay()],
              ),
          ],
        );
      });

  // An old entry can hold a nutriment that is not a number (#1254), which
  // would otherwise blank its whole day and the total.
  static PeriodFiguresEntity _figuresOf(IntakeEntity intake) =>
      PeriodFiguresEntity(
        kcal: _finiteOrZero(intake.totalKcal),
        carbs: _finiteOrZero(intake.totalCarbsGram),
        fat: _finiteOrZero(intake.totalFatsGram),
        protein: _finiteOrZero(intake.totalProteinsGram),
      );

  static double _finiteOrZero(double value) => value.isFinite ? value : 0;
}
