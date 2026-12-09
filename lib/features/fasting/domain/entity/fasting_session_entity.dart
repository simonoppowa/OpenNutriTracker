import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/fasting_session_dbo.dart';

/// Plain domain model for a fasting session. End-state is represented by two
/// independent timestamps so the UI never has to ask "did the user fail" —
/// the natural-completion and user-cancellation paths read identically from
/// the data layer and only differ in which timestamp is set.
class FastingSessionEntity extends Equatable {
  final String id;
  final DateTime startedAt;
  final int targetDurationMinutes;
  final DateTime? completedAt;
  final DateTime? cancelledAt;
  final String? planId;
  final String? mood;
  final String? note;

  const FastingSessionEntity({
    required this.id,
    required this.startedAt,
    required this.targetDurationMinutes,
    this.completedAt,
    this.cancelledAt,
    this.planId,
    this.mood,
    this.note,
  });

  bool get isActive => completedAt == null && cancelledAt == null;

  Duration get targetDuration => Duration(minutes: targetDurationMinutes);

  DateTime get targetEndAt => startedAt.add(targetDuration);

  DateTime? get endedAt => completedAt ?? cancelledAt;

  Duration elapsedAt(DateTime now) {
    final diff = now.difference(startedAt);
    return diff.isNegative ? Duration.zero : diff;
  }

  Duration get actualDuration =>
      endedAt != null ? endedAt!.difference(startedAt) : Duration.zero;

  factory FastingSessionEntity.fromDBO(FastingSessionDBO dbo) =>
      FastingSessionEntity(
        id: dbo.id,
        startedAt: dbo.startedAt,
        targetDurationMinutes: dbo.targetDurationMinutes,
        completedAt: dbo.completedAt,
        cancelledAt: dbo.cancelledAt,
        planId: dbo.planId,
        mood: dbo.mood,
        note: dbo.note,
      );

  FastingSessionDBO toDBO() => FastingSessionDBO(
    id: id,
    startedAt: startedAt,
    targetDurationMinutes: targetDurationMinutes,
    completedAt: completedAt,
    cancelledAt: cancelledAt,
    planId: planId,
    mood: mood,
    note: note,
  );

  FastingSessionEntity copyWith({
    DateTime? startedAt,
    int? targetDurationMinutes,
    DateTime? completedAt,
    DateTime? cancelledAt,
    String? planId,
    String? mood,
    String? note,
  }) {
    return FastingSessionEntity(
      id: id,
      startedAt: startedAt ?? this.startedAt,
      targetDurationMinutes:
          targetDurationMinutes ?? this.targetDurationMinutes,
      completedAt: completedAt ?? this.completedAt,
      cancelledAt: cancelledAt ?? this.cancelledAt,
      planId: planId ?? this.planId,
      mood: mood ?? this.mood,
      note: note ?? this.note,
    );
  }

  @override
  List<Object?> get props => [
    id,
    startedAt,
    targetDurationMinutes,
    completedAt,
    cancelledAt,
    planId,
    mood,
    note,
  ];
}
