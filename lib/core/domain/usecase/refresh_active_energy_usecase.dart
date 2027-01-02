import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/health/health_active_energy_reader.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/refresh_today_goals_usecase.dart';
import 'package:opennutritracker/core/utils/calc/active_energy_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

/// A read under way, and what it is for.
typedef _Read = ({
  ProfileStamp profile,
  String day,
  int dayStartMinutes,
  Future<bool> result,
});

/// Keeps the calorie goal from active energy (#1756) up to date, and
/// switches it on and off. iOS only, see [isSupported].
///
/// The value is stored with its day, so that the goal never waits for Apple
/// Health. Apple Health is read outside the tracked-day lock: an answer can
/// take a while, and everything that may have changed by then is checked
/// again before it is stored.
class RefreshActiveEnergyUsecase {
  static final _log = Logger('RefreshActiveEnergyUsecase');

  final HealthActiveEnergyReader _reader;
  final ConfigRepository _configRepository;
  final RefreshTodayGoalsUsecase _refreshTodayGoalsUsecase;
  final GetTrackedDayUsecase _getTrackedDayUsecase;

  /// How long a read may take. One that never answers would otherwise keep
  /// every later one waiting.
  final Duration _timeLimit;

  _Read? _inFlight;

  RefreshActiveEnergyUsecase(
    this._reader,
    this._configRepository,
    this._refreshTodayGoalsUsecase,
    this._getTrackedDayUsecase, {
    Duration timeLimit = const Duration(seconds: 30),
  }) : _timeLimit = timeLimit;

  bool get isSupported => _reader.isSupported;

  /// Reads the active energy of today, when the goal goes by it, and writes
  /// the goal onto today's row. Creates no row.
  ///
  /// Returns whether the goal may have changed, so that the caller only loads
  /// again when there is something new. Never throws: nobody waits for it.
  Future<bool> refresh() async {
    if (!isSupported) return false;
    try {
      final profile = ProfileStamp.now();
      final config = await _configRepository.getConfig();
      final today = _todayOf(config);
      // Also not with a goal the user set: nothing would use the value.
      if (config.activeEnergyFor(today) == null) return false;

      final day = today.toParsedDay();
      final dayStartMinutes = config.dayStartOffsetTotalMinutes;
      final running = _inFlight;
      if (running != null &&
          running.profile.isCurrent &&
          running.day == day &&
          running.dayStartMinutes == dayStartMinutes) {
        return await running.result;
      }
      final read = (
        profile: profile,
        day: day,
        dayStartMinutes: dayStartMinutes,
        result: _readAndStore(today, dayStartMinutes, profile),
      );
      _inFlight = read;
      try {
        return await read.result;
      } finally {
        if (identical(_inFlight?.result, read.result)) _inFlight = null;
      }
    } catch (error, stackTrace) {
      _log.warning('Could not refresh the active energy', error, stackTrace);
      return false;
    }
  }

  Future<bool> _readAndStore(
    DateTime today,
    int dayStartMinutes,
    ProfileStamp profile,
  ) async {
    final window = DayBoundaryCalc.logicalDayWindow(today, dayStartMinutes);
    var reading = await _reader
        .read(from: window.start, to: window.end)
        .timeout(
          _timeLimit,
          onTimeout: () => const ActiveEnergyReading.missing(
            ActiveEnergyFallback.readFailed,
          ),
        );
    if (reading.kcal != null && !ActiveEnergyGoalCalc.isUsable(reading)) {
      reading = const ActiveEnergyReading.missing(
        ActiveEnergyFallback.implausible,
      );
    }

    final changed = await withTrackedDayLockOnProfile(() async {
      final config = await _configRepository.getConfig();
      // The day, "Day starts at", the switch or a goal of the user's own may
      // have changed meanwhile. The value is then not one for today's goal.
      final before = config.activeEnergyFor(today);
      if (before == null ||
          config.dayStartOffsetTotalMinutes != dayStartMinutes) {
        return false;
      }
      // An error says nothing about the value read earlier today, and the
      // goal would jump for it.
      final keepsEarlier =
          reading.fallback == ActiveEnergyFallback.readFailed &&
          before.kcal != null;
      if (!keepsEarlier) {
        await _configRepository.setConfigActiveEnergyOfDay(
          ActiveEnergyOfDay(
            day: today.toParsedDay(),
            dayStartMinutes: dayStartMinutes,
            reading: reading,
          ),
        );
      }
      final wroteRow = await _refreshTodayGoalsUsecase.refreshIfOutdated(
        _getTrackedDayUsecase,
      );
      return wroteRow || !keepsEarlier && reading.kcal != before.kcal;
    }, startedOn: profile);
    return changed ?? false;
  }

  /// Asks for the permission, switches the goal from active energy on and
  /// reads the first value. Returns false, with nothing changed, when the
  /// permission could not be asked for.
  ///
  /// A refused permission still switches it on: iOS does not say that it was
  /// refused. There is then no value, and the goal stays as it was.
  Future<bool> turnOn() async {
    final profile = ProfileStamp.now();
    if (!await _reader.requestPermission()) return false;
    final stored = await withTrackedDayLockOnProfile(() async {
      await _configRepository.setConfigActiveEnergyGoalEnabled(true);
      return true;
    }, startedOn: profile);
    if (stored == null) return false;
    await refresh();
    return true;
  }

  /// Switches it off and gives today the goal by activity level again. Past
  /// days keep the goal they ended with.
  Future<void> turnOff() => withTrackedDayLockOnProfile(() async {
    await _configRepository.setConfigActiveEnergyGoalEnabled(false);
    await _refreshTodayGoalsUsecase.refreshTodayGoals();
  });

  static DateTime _todayOf(ConfigEntity config) =>
      DayBoundaryCalc.currentLogicalDayMinutes(
        config.dayStartOffsetTotalMinutes,
      );
}
