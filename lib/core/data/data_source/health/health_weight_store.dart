import 'package:flutter/services.dart';
import 'package:health/health.dart';
import 'package:opennutritracker/core/data/data_source/health/health_package_service.dart';

/// The body weight records this app writes to the platform health store.
///
/// Apart from `HealthService`, which only reads: the write is its own opt-in
/// with its own permission, and asks for nothing else.
abstract class HealthWeightStore {
  Future<bool> isAvailable();

  /// Asks the user for write access to body weight, and returns whether it
  /// is held afterwards.
  Future<bool> requestPermission();

  /// Whether write access is held now. The user can withdraw it in the
  /// system settings at any time.
  Future<bool> hasPermission();

  /// Makes [weightKg] the only record this app has at [time].
  ///
  /// Safe to repeat after a failure whose outcome is unknown: what an
  /// earlier attempt left at [time] is removed first.
  Future<void> put(DateTime time, double weightKg);

  /// Removes the record this app has at [time]. Not an error when there is
  /// none. Records of other apps are never touched.
  Future<void> remove(DateTime time);
}

/// [HealthWeightStore] on top of the `health` plugin: Health Connect on
/// Android, HealthKit on iOS.
class HealthPackageWeightStore implements HealthWeightStore {
  static const _types = [HealthDataType.WEIGHT];
  static const _access = [HealthDataAccess.WRITE];

  /// How far around a record's time a removal looks. Both stores keep the
  /// time to the millisecond, but HealthKit does so in fractions of a second.
  static const _timeTolerance = Duration(milliseconds: 5);

  final Health _health;
  final HealthTargetPlatform _platform;
  final MethodChannel _healthConnect;

  HealthPackageWeightStore({
    Health? health,
    HealthTargetPlatform? platform,
    MethodChannel healthConnect = const MethodChannel(
      'com.opennutritracker/health_connect',
    ),
  }) : _health = health ?? Health(),
       _platform = platform ?? HealthTargetPlatform.current,
       _healthConnect = healthConnect;

  @override
  Future<bool> isAvailable() async =>
      _platform != HealthTargetPlatform.unsupported &&
      await _health.isHealthConnectAvailable();

  @override
  Future<bool> requestPermission() async {
    if (!await _health.requestAuthorization(_types, permissions: _access)) {
      return false;
    }
    // HealthKit answers "the sheet was shown", not "access was given".
    return hasPermission();
  }

  @override
  Future<bool> hasPermission() async {
    // Not through the plugin on Android: its check takes the process down
    // when Health Connect refuses the call. See
    // `HealthConnectWorkoutReader.hasWorkoutReadPermissions`.
    final held = _platform == HealthTargetPlatform.android
        ? await _healthConnect.invokeMethod<bool>('hasWeightWritePermission')
        : await _health.hasPermissions(_types, permissions: _access);
    return held ?? false;
  }

  @override
  Future<void> put(DateTime time, double weightKg) async {
    await remove(time);
    final written = await _health.writeHealthData(
      value: weightKg,
      unit: HealthDataUnit.KILOGRAM,
      type: HealthDataType.WEIGHT,
      startTime: time,
      recordingMethod: RecordingMethod.manual,
    );
    if (!written) throw StateError('The health store did not take a weight');
  }

  @override
  Future<void> remove(DateTime time) async {
    // Both stores limit this to records of the calling app.
    final removed = await _health.delete(
      type: HealthDataType.WEIGHT,
      startTime: time.subtract(_timeTolerance),
      endTime: time.add(_timeTolerance),
    );
    if (!removed) throw StateError('The health store did not remove a weight');
  }
}
