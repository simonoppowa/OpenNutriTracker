import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_session_entity.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_stage_entity.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/acknowledge_fasting_warning_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/cancel_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/complete_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/get_active_fasting_session_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/get_fasting_history_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/start_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/update_fasting_session_usecase.dart';

sealed class FastingEvent extends Equatable {
  const FastingEvent();

  @override
  List<Object?> get props => [];
}

class FastingLoadRequested extends FastingEvent {
  const FastingLoadRequested();
}

class FastingWarningAcknowledged extends FastingEvent {
  const FastingWarningAcknowledged();
}

class FastingStartRequested extends FastingEvent {
  final int targetDurationMinutes;
  final DateTime? startedAt;
  final String? planId;

  const FastingStartRequested(
    this.targetDurationMinutes, {
    this.startedAt,
    this.planId,
  });

  @override
  List<Object?> get props => [targetDurationMinutes, startedAt, planId];
}

class FastingCancelRequested extends FastingEvent {
  const FastingCancelRequested();
}

class FastingStartTimeUpdated extends FastingEvent {
  final DateTime startedAt;

  const FastingStartTimeUpdated(this.startedAt);

  @override
  List<Object?> get props => [startedAt];
}

class FastingTargetUpdated extends FastingEvent {
  final int targetDurationMinutes;

  const FastingTargetUpdated(this.targetDurationMinutes);

  @override
  List<Object?> get props => [targetDurationMinutes];
}

class FastingJournalUpdated extends FastingEvent {
  final String sessionId;
  final String? mood;
  final String? note;

  const FastingJournalUpdated({required this.sessionId, this.mood, this.note});

  @override
  List<Object?> get props => [sessionId, mood, note];
}

/// Internal tick driven by the bloc's own periodic timer. Surfaces so the UI
/// can re-render the elapsed/remaining strings every second and so the bloc
/// can detect when the target duration has been reached.
class FastingTicked extends FastingEvent {
  final DateTime now;

  const FastingTicked(this.now);

  @override
  List<Object?> get props => [now];
}

sealed class FastingState extends Equatable {
  const FastingState();

  @override
  List<Object?> get props => [];
}

class FastingInitial extends FastingState {
  const FastingInitial();
}

class FastingWarningRequired extends FastingState {
  const FastingWarningRequired();
}

class FastingIdle extends FastingState {
  final List<FastingSessionEntity> history;

  const FastingIdle({this.history = const []});

  Duration get totalFastedDuration => history.fold(
    Duration.zero,
    (sum, s) =>
        sum + (s.actualDuration.isNegative ? Duration.zero : s.actualDuration),
  );

  @override
  List<Object?> get props => [history];
}

class FastingActive extends FastingState {
  final FastingSessionEntity session;
  final DateTime now;

  const FastingActive({required this.session, required this.now});

  Duration get elapsed => session.elapsedAt(now);
  Duration get target => session.targetDuration;
  DateTime get targetEndAt => session.targetEndAt;
  Duration get remaining {
    final diff = target - elapsed;
    return diff.isNegative ? Duration.zero : diff;
  }

  bool get hasReachedTarget => elapsed >= target;

  FastingStageEntity get currentStage =>
      FastingStageEntity.stageForElapsed(elapsed);

  double get stageProgress => currentStage.progressAt(elapsed);

  @override
  List<Object?> get props => [session, now];
}

class FastingCompleted extends FastingState {
  final FastingSessionEntity session;

  const FastingCompleted(this.session);

  @override
  List<Object?> get props => [session];
}

class FastingBloc extends Bloc<FastingEvent, FastingState> {
  final GetConfigUsecase _getConfig;
  final GetActiveFastingSessionUseCase _getActive;
  final StartFastingUseCase _start;
  final CancelFastingUseCase _cancel;
  final CompleteFastingUseCase _complete;
  final AcknowledgeFastingWarningUseCase _acknowledge;
  final UpdateFastingSessionUseCase _updateSession;
  final GetFastingHistoryUseCase _getHistory;

  Timer? _ticker;

  FastingBloc(
    this._getConfig,
    this._getActive,
    this._start,
    this._cancel,
    this._complete,
    this._acknowledge,
    this._updateSession,
    this._getHistory,
  ) : super(const FastingInitial()) {
    on<FastingLoadRequested>(_onLoad);
    on<FastingWarningAcknowledged>(_onAcknowledged);
    on<FastingStartRequested>(_onStart);
    on<FastingCancelRequested>(_onCancel);
    on<FastingStartTimeUpdated>(_onStartTimeUpdated);
    on<FastingTargetUpdated>(_onTargetUpdated);
    on<FastingJournalUpdated>(_onJournalUpdated);
    on<FastingTicked>(_onTick);
  }

  Future<void> _onLoad(
    FastingLoadRequested event,
    Emitter<FastingState> emit,
  ) async {
    final config = await _getConfig.getConfig();
    if (!config.fastingWarningAcknowledged) {
      emit(const FastingWarningRequired());
      return;
    }
    await _emitFromCurrentSession(emit);
  }

  Future<void> _onAcknowledged(
    FastingWarningAcknowledged event,
    Emitter<FastingState> emit,
  ) async {
    await _acknowledge();
    await _emitFromCurrentSession(emit);
  }

  Future<void> _emitFromCurrentSession(Emitter<FastingState> emit) async {
    final active = await _getActive();
    if (active == null) {
      _ticker?.cancel();
      final history = await _getHistory();
      emit(FastingIdle(history: history));
      return;
    }
    final now = DateTime.now();
    if (active.elapsedAt(now) >= active.targetDuration) {
      _ticker?.cancel();
      final completed = await _complete(active, now: now);
      emit(FastingCompleted(completed));
      return;
    }
    emit(FastingActive(session: active, now: now));
    _startTicker();
  }

  Future<void> _onStart(
    FastingStartRequested event,
    Emitter<FastingState> emit,
  ) async {
    final now = DateTime.now();
    final session = await _start(
      targetDurationMinutes: event.targetDurationMinutes,
      startedAt: event.startedAt,
      planId: event.planId,
      now: now,
    );
    if (event.startedAt != null &&
        session.elapsedAt(now) >= session.targetDuration) {
      _ticker?.cancel();
      final completed = await _complete(session, now: now);
      emit(FastingCompleted(completed));
      return;
    }
    emit(FastingActive(session: session, now: now));
    _startTicker();
  }

  Future<void> _onCancel(
    FastingCancelRequested event,
    Emitter<FastingState> emit,
  ) async {
    final current = state;
    if (current is! FastingActive) return;
    _ticker?.cancel();
    await _cancel(current.session);
    final history = await _getHistory();
    emit(FastingIdle(history: history));
  }

  Future<void> _onStartTimeUpdated(
    FastingStartTimeUpdated event,
    Emitter<FastingState> emit,
  ) async {
    final current = state;
    if (current is! FastingActive) return;
    final now = DateTime.now();
    final updated = await _updateSession(
      current.session.copyWith(startedAt: event.startedAt),
    );
    if (updated.elapsedAt(now) >= updated.targetDuration) {
      _ticker?.cancel();
      final completed = await _complete(updated, now: now);
      emit(FastingCompleted(completed));
    } else {
      emit(FastingActive(session: updated, now: now));
    }
  }

  Future<void> _onTargetUpdated(
    FastingTargetUpdated event,
    Emitter<FastingState> emit,
  ) async {
    final current = state;
    if (current is! FastingActive) return;
    final now = DateTime.now();
    final updated = await _updateSession(
      current.session.copyWith(
        targetDurationMinutes: event.targetDurationMinutes,
      ),
    );
    if (updated.elapsedAt(now) >= updated.targetDuration) {
      _ticker?.cancel();
      final completed = await _complete(updated, now: now);
      emit(FastingCompleted(completed));
    } else {
      emit(FastingActive(session: updated, now: now));
    }
  }

  Future<void> _onJournalUpdated(
    FastingJournalUpdated event,
    Emitter<FastingState> emit,
  ) async {
    final current = state;
    if (current is FastingActive && current.session.id == event.sessionId) {
      final updated = await _updateSession(
        current.session.copyWith(mood: event.mood, note: event.note),
      );
      emit(FastingActive(session: updated, now: DateTime.now()));
    } else if (current is FastingCompleted &&
        current.session.id == event.sessionId) {
      final updated = await _updateSession(
        current.session.copyWith(mood: event.mood, note: event.note),
      );
      emit(FastingCompleted(updated));
    } else if (current is FastingIdle) {
      final target = current.history
          .where((s) => s.id == event.sessionId)
          .firstOrNull;
      if (target != null) {
        await _updateSession(
          target.copyWith(mood: event.mood, note: event.note),
        );
        final history = await _getHistory();
        emit(FastingIdle(history: history));
      }
    }
  }

  Future<void> _onTick(FastingTicked event, Emitter<FastingState> emit) async {
    final current = state;
    if (current is! FastingActive) return;
    final updated = FastingActive(session: current.session, now: event.now);
    if (updated.hasReachedTarget) {
      _ticker?.cancel();
      final completed = await _complete(current.session, now: event.now);
      emit(FastingCompleted(completed));
    } else {
      emit(updated);
    }
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      add(FastingTicked(DateTime.now()));
    });
  }

  @override
  Future<void> close() {
    _ticker?.cancel();
    return super.close();
  }
}
