import 'package:opennutritracker/core/data/data_source/health/external_workout.dart';
import 'package:opennutritracker/core/data/data_source/health/health_export_records.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';

/// The [HealthService] used when there is no health store to talk to —
/// an unsupported platform, or a plugin that failed to initialise.
///
/// It reports itself unavailable rather than pretending to work, so the
/// settings screen can say why the feature is off instead of silently doing
/// nothing when the user flips the switch.
class NoopHealthService implements HealthService {
  const NoopHealthService();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<bool> requestPermissions() async => false;

  @override
  Future<bool> isActiveCaloriesGrantMissing() async => false;

  @override
  Future<List<ExternalWorkout>> readWorkouts({
    required DateTime from,
    required DateTime to,
  }) async => const <ExternalWorkout>[];

  @override
  Future<double?> readLatestBodyFatPercent() async => null;

  @override
  Future<bool> requestExportPermissions() async => false;

  @override
  Future<bool> hasExportPermissions() async => false;

  @override
  Future<Set<ExportedNutrient>> writableNutrients() async => const {};

  @override
  Future<void> replaceExportedDay({
    required DateTime from,
    required DateTime to,
    required List<ExportedMeal> meals,
    required List<ExportedWater> water,
    required List<ExportedWeight> weights,
  }) async => throw StateError('No health store on this platform');

  @override
  Future<void> clearExported({
    required DateTime from,
    required DateTime to,
  }) async => throw StateError('No health store on this platform');
}
