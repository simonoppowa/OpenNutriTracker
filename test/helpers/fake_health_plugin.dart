import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';

/// The weight side of the `health` plugin, over a store that behaves as both
/// platforms do: writing twice at one time leaves two records, and a removal
/// takes every record of this app in `[start, end)`.
class FakeHealthPlugin extends Fake implements Health {
  final records = <({DateTime time, double weightKg})>[];

  List<double> get weights => [for (final record in records) record.weightKg];

  bool available = true;
  bool? permitted = true;

  /// What the permission request leaves [permitted] at.
  bool grantsRequest = true;

  /// Writes and removals answer false and change nothing.
  bool refuses = false;

  /// Writes are stored, but their answer is lost.
  bool losesAnswers = false;

  /// Runs once the next write is stored, before it answers.
  Future<void> Function()? duringNextWrite;

  final requested = <(HealthDataType, HealthDataAccess)>[];
  final units = <HealthDataUnit?>{};
  final methods = <RecordingMethod>{};
  int calls = 0;

  @override
  Future<bool> isHealthConnectAvailable() async => available;

  @override
  Future<bool> requestAuthorization(
    List<HealthDataType> types, {
    List<HealthDataAccess>? permissions,
  }) async {
    for (var i = 0; i < types.length; i++) {
      requested.add((types[i], permissions![i]));
    }
    permitted = grantsRequest;
    return true;
  }

  @override
  Future<bool?> hasPermissions(
    List<HealthDataType> types, {
    List<HealthDataAccess>? permissions,
  }) async => permitted;

  @override
  Future<bool> writeHealthData({
    required double value,
    HealthDataUnit? unit,
    required HealthDataType type,
    required DateTime startTime,
    String? clientRecordId,
    double? clientRecordVersion,
    DateTime? endTime,
    RecordingMethod recordingMethod = RecordingMethod.automatic,
  }) async {
    calls++;
    expect(type, HealthDataType.WEIGHT);
    if (refuses) return false;
    records.add((time: startTime, weightKg: value));
    units.add(unit);
    methods.add(recordingMethod);
    final during = duringNextWrite;
    duringNextWrite = null;
    if (during != null) await during();
    if (losesAnswers) throw StateError('connection lost');
    return true;
  }

  @override
  Future<bool> delete({
    required HealthDataType type,
    required DateTime startTime,
    DateTime? endTime,
  }) async {
    calls++;
    expect(type, HealthDataType.WEIGHT);
    if (refuses) return false;
    records.removeWhere(
      (record) =>
          !record.time.isBefore(startTime) && record.time.isBefore(endTime!),
    );
    return true;
  }
}
