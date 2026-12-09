import 'package:equatable/equatable.dart';

/// Identifiers for the metabolic body stages during a fast.
enum FastingStageType {
  digesting,
  bloodSugarDrop,
  fatBurning,
  ketosis,
  autophagy,
  deepRenewal,
}

/// Represents a metabolic body stage with its hour boundaries.
class FastingStageEntity extends Equatable {
  final FastingStageType type;
  final int startHour;
  final int? endHour;

  const FastingStageEntity({
    required this.type,
    required this.startHour,
    this.endHour,
  });

  static const List<FastingStageEntity> allStages = [
    FastingStageEntity(
      type: FastingStageType.digesting,
      startHour: 0,
      endHour: 4,
    ),
    FastingStageEntity(
      type: FastingStageType.bloodSugarDrop,
      startHour: 4,
      endHour: 12,
    ),
    FastingStageEntity(
      type: FastingStageType.fatBurning,
      startHour: 12,
      endHour: 16,
    ),
    FastingStageEntity(
      type: FastingStageType.ketosis,
      startHour: 16,
      endHour: 24,
    ),
    FastingStageEntity(
      type: FastingStageType.autophagy,
      startHour: 24,
      endHour: 48,
    ),
    FastingStageEntity(
      type: FastingStageType.deepRenewal,
      startHour: 48,
      endHour: null,
    ),
  ];

  /// Returns the active stage for the given [elapsed] duration.
  static FastingStageEntity stageForElapsed(Duration elapsed) {
    final hours = elapsed.inMinutes / 60.0;
    for (final stage in allStages) {
      if (stage.endHour == null || hours < stage.endHour!) {
        return stage;
      }
    }
    return allStages.last;
  }

  /// Returns the progress (0.0 to 1.0) within this stage for [elapsed].
  double progressAt(Duration elapsed) {
    final elapsedHours = elapsed.inSeconds / 3600.0;
    if (elapsedHours <= startHour) return 0.0;
    if (endHour == null) return 1.0;
    final span = endHour! - startHour;
    if (span <= 0) return 1.0;
    return ((elapsedHours - startHour) / span).clamp(0.0, 1.0);
  }

  /// Whether this stage has been completed for [elapsed].
  bool isCompletedAt(Duration elapsed) {
    if (endHour == null) return false;
    return (elapsed.inSeconds / 3600.0) >= endHour!;
  }

  /// Whether this stage is currently active for [elapsed].
  bool isActiveAt(Duration elapsed) => stageForElapsed(elapsed) == this;

  @override
  List<Object?> get props => [type, startHour, endHour];
}
