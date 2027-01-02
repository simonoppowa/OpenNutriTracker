import 'package:health/health.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/health/health_package_service.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';

/// Reads active energy from Apple Health (#1756). iOS only: Google refused
/// this app's further health permissions (#1123).
///
/// Apart from `HealthService`, so that the workout import never asks for
/// this type. `RefreshActiveEnergyUsecase` decides when it is asked, see
/// `docs/active-energy-goal.md`.
class HealthActiveEnergyReader {
  static const _types = [HealthDataType.ACTIVE_ENERGY_BURNED];

  /// How far back an empty day looks for any energy at all, see [read].
  static const _lookback = Duration(days: 7);

  static final _log = Logger('HealthActiveEnergyReader');
  final Health _health;
  final HealthTargetPlatform _platform;

  HealthActiveEnergyReader(this._health, {HealthTargetPlatform? platform})
    : _platform = platform ?? HealthTargetPlatform.current;

  bool get isSupported => _platform == HealthTargetPlatform.ios;

  /// Shows the system's permission sheet, and returns whether that worked.
  /// Not whether access was given: iOS does not tell. [read] answers
  /// [ActiveEnergyFallback.noData] when it was not.
  Future<bool> requestPermission() async {
    if (!isSupported) return false;
    try {
      return await _health.requestAuthorization(
        _types,
        permissions: const [HealthDataAccess.READ],
      );
    } catch (error, stackTrace) {
      _log.warning('Could not ask for active energy', error, stackTrace);
      return false;
    }
  }

  /// The active energy from [from] to [to], which
  /// `DayBoundaryCalc.logicalDayWindow` gives for a day.
  ///
  /// Never throws: every failure is a reading that says what is missing.
  ///
  /// A day can be empty because it has only just begun. When the week before
  /// has energy, access works and today is 0 so far; otherwise the goal
  /// would start each day at the activity level and drop at the first step.
  Future<ActiveEnergyReading> read({
    required DateTime from,
    required DateTime to,
  }) async {
    if (!isSupported) {
      return const ActiveEnergyReading.missing(
        ActiveEnergyFallback.unavailable,
      );
    }
    try {
      final kcal = await _mergedTotal(from, to);
      if (kcal != null) return ActiveEnergyReading.measured(kcal);
      if (to.isAfter(from) &&
          await _mergedTotal(from.subtract(_lookback), from) != null) {
        return const ActiveEnergyReading.measured(0);
      }
      return const ActiveEnergyReading.missing(ActiveEnergyFallback.noData);
    } catch (error, stackTrace) {
      _log.warning('Could not read active energy', error, stackTrace);
      return const ActiveEnergyReading.missing(ActiveEnergyFallback.readFailed);
    }
  }

  /// The total Apple Health itself shows for the time, null when it has none.
  ///
  /// The interval query answers with HealthKit's statistics, which count a
  /// minute that both an iPhone and an Apple Watch recorded once. Summing
  /// the samples of `getHealthDataFromTypes` would count it twice. With an
  /// interval as long as the window, one bucket is the whole window; HealthKit
  /// can add the next one, which begins at its end.
  Future<double?> _mergedTotal(DateTime from, DateTime to) async {
    final length = to.difference(from);
    // HealthKit does not take a statistics query with an empty interval.
    if (length <= Duration.zero) return null;
    final buckets = await _health.getHealthIntervalDataFromTypes(
      startDate: from,
      endDate: to,
      types: _types,
      interval: (length.inMicroseconds / Duration.microsecondsPerSecond).ceil(),
    );
    final inWindow = buckets.where((bucket) => bucket.dateFrom.isBefore(to));
    if (inWindow.isEmpty) return null;
    final value = inWindow.first.value;
    if (value is! NumericHealthValue) {
      throw StateError('Active energy came as ${value.runtimeType}');
    }
    return value.numericValue.toDouble();
  }
}
