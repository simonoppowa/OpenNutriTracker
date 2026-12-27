import 'package:opennutritracker/core/data/data_source/health/external_workout.dart';

/// Thrown when the grants a read needs are found missing before it starts.
///
/// Its own type so the settings screen can send the user to the permissions
/// for this and not for every failure. A grant revoked during a read arrives
/// as the platform's own error instead.
class HealthAccessDeniedError extends StateError {
  HealthAccessDeniedError(super.message);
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

  /// Whether active calories could still be granted and are not. Only Android
  /// asks for them separately, and they are optional: users who switched the
  /// import on before the app asked for them do not hold the grant. Throws
  /// like [readWorkouts].
  Future<bool> isActiveCaloriesGrantMissing();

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
}
