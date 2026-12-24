import 'package:opennutritracker/core/data/data_source/health/external_workout.dart';
import 'package:opennutritracker/core/data/data_source/health/health_export_records.dart';

/// The health store no longer lets this app write meals and water. Told apart
/// from every other failure because the user's lever is a different one.
class HealthExportPermissionException implements Exception {
  const HealthExportPermissionException();

  @override
  String toString() => 'Write access to meals and water is not granted';
}

/// The app's whole surface onto the platform health store — Health Connect
/// on Android, Apple Health on iOS.
///
/// Everything the `health` plugin can throw at us stops here: the plugin is
/// only ever touched by [HealthService] implementations, so the import
/// pipeline, its use case and its tests never load a method channel.
abstract class HealthService {
  /// Whether this device can serve health data at all — right platform, and
  /// on Android a Health Connect install that is actually usable.
  Future<bool> isAvailable();

  /// Asks the user for read access to workouts and body fat percentage.
  /// Returns whether the request came back granted.
  Future<bool> requestPermissions();

  /// Workout records overlapping `[from, to]`, oldest-first ordering not
  /// guaranteed. Throws if the platform refuses the read (revoked
  /// permission, Health Connect uninstalled) — callers decide whether that
  /// is a background hiccup to log or a failure to show the user.
  Future<List<ExternalWorkout>> readWorkouts({
    required DateTime from,
    required DateTime to,
  });

  /// Most recent body fat percentage on record, as a percentage in 0..100.
  /// Null when nothing is recorded or the read was not permitted — the
  /// suggestion calculator treats that as "fall back to BMI".
  Future<double?> readLatestBodyFatPercent();

  /// Asks the user for write access to meals and water. Returns whether the
  /// request came back granted.
  Future<bool> requestExportPermissions();

  /// Whether every write grant the export needs is held now, without asking
  /// the user. Throws when the health store does not answer.
  Future<bool> hasExportPermissions();

  /// Replaces this app's own meal and water records starting in `[from, to)`
  /// with [meals] and [water]. Throws if the platform refuses any step.
  Future<void> replaceExportedDay({
    required DateTime from,
    required DateTime to,
    required List<ExportedMeal> meals,
    required List<ExportedWater> water,
  });
}
