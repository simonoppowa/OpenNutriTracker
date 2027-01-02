import 'package:opennutritracker/core/data/data_source/health/external_workout.dart';
import 'package:opennutritracker/core/data/data_source/health/health_export_records.dart';

/// The health store no longer lets this app write meals, water and weight.
/// Told apart from every other failure because the user's lever is a different
/// one.
class HealthExportPermissionException implements Exception {
  const HealthExportPermissionException();

  @override
  String toString() => 'Write access to meals, water and weight is not granted';
}

/// A write or a delete the health store has left unanswered for so long that
/// it was given up on. It may still take effect, so what the store holds is
/// only settled once [outstanding] ends.
class HealthStoreSilentException implements Exception {
  /// Ends, without an error, when the call does. Never, if the store is gone
  /// for good.
  final Future<void> outstanding;

  /// Whether it may still add entries, rather than only remove some.
  final bool mayWrite;

  const HealthStoreSilentException(this.outstanding, {required this.mayWrite});

  @override
  String toString() => 'The health store did not answer';
}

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

  /// Asks the user for write access to meals, water and weight. Returns whether
  /// all of it is held afterwards, the [writableNutrients] aside.
  Future<bool> requestExportPermissions();

  /// Whether every write grant the export needs is held now, without asking
  /// the user. Throws [HealthStoreSilentException] when the health store does
  /// not answer.
  Future<bool> hasExportPermissions();

  /// The further nutrients a meal may be written with now, without asking the
  /// user. HealthKit asks for each on its own and refuses a whole meal over
  /// one that is not allowed, so the others have to be left out of it. Throws
  /// as [hasExportPermissions] does.
  Future<Set<ExportedNutrient>> writableNutrients();

  /// Replaces this app's own meal, water and weight records starting in
  /// `[from, to)` with [meals], [water] and [weights]. Throws if the platform
  /// refuses any step, and [HealthStoreSilentException], with no further step
  /// taken, if one is not answered.
  Future<void> replaceExportedDay({
    required DateTime from,
    required DateTime to,
    required List<ExportedMeal> meals,
    required List<ExportedWater> water,
    required List<ExportedWeight> weights,
  });

  /// Removes this app's own meal, water and weight records starting in
  /// `[from, to)` for good. A type the platform refuses does not keep the others from
  /// being removed; throws at the end if any was, and as
  /// [replaceExportedDay] does if one is not answered.
  Future<void> clearExported({required DateTime from, required DateTime to});
}
