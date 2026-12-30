import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_session_entity.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/acknowledge_fasting_warning_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/cancel_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/complete_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/get_active_fasting_session_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/start_fasting_usecase.dart';

// TODO(#84 follow-up): optional local notification when the timer reaches its
// target. The existing `NotificationService` is wired to flutter_local_notifications;
// a follow-up PR can schedule a one-shot at startedAt + targetDuration so the
// user can dismiss the app without losing the chime. Skipped in v1 to keep the
// initial surface area small and the no-streaks framing unambiguous.

sealed class FastingEvent extends Equatable {
  const FastingEvent();

  @override
  List<Object?> get props => [];
}

class FastingLoadRequested extends FastingEvent {
  /// Whether a fast that reaches its target is stored as completed.
  ///
  /// False for a view that only announces it, like Home's chip. The session
  /// then stays open in the database until the fasting screen has shown it,
  /// so a finished fast is not lost when the app closes in between.
  final bool storesCompletion;

  const FastingLoadRequested({this.storesCompletion = true});

  @override
  List<Object?> get props => [storesCompletion];
}

class FastingWarningAcknowledged extends FastingEvent {
  const FastingWarningAcknowledged();
}

class FastingStartRequested extends FastingEvent {
  final int targetDurationMinutes;

  const FastingStartRequested(this.targetDurationMinutes);

  @override
  List<Object?> get props => [targetDurationMinutes];
}

class FastingCancelRequested extends FastingEvent {
  const FastingCancelRequested();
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
  const FastingIdle();
}

class FastingActive extends FastingState {
  final FastingSessionEntity session;
  final DateTime now;

  const FastingActive({required this.session, required this.now});

  Duration get elapsed => session.elapsedAt(now);
  Duration get target => session.targetDuration;
  Duration get remaining {
    final diff = target - elapsed;
    return diff.isNegative ? Duration.zero : diff;
  }

  bool get hasReachedTarget => elapsed >= target;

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
  final _log = Logger('FastingBloc');
  bool _storesCompletion = true;

  final GetConfigUsecase _getConfig;
  final GetActiveFastingSessionUseCase _getActive;
  final StartFastingUseCase _start;
  final CancelFastingUseCase _cancel;
  final CompleteFastingUseCase _complete;
  final AcknowledgeFastingWarningUseCase _acknowledge;

  /// Whether the user can see the app. The timer can run on for a while after
  /// the phone is locked, and a fast finished then was shown to nobody.
  final bool Function() _isOnScreen;

  Timer? _ticker;

  /// The profile the shown fast was read from, null before the first load.
  ProfileStamp? _loadedOn;

  /// False after a profile switch, until the next load. The fast shown and its
  /// timer are the previous profile's then, so nothing may be stored. Check it
  /// right before a write, which picks its box at once.
  bool get _showsActiveProfile => _loadedOn?.isCurrent ?? true;

  FastingBloc(
    this._getConfig,
    this._getActive,
    this._start,
    this._cancel,
    this._complete,
    this._acknowledge, {
    bool Function() isOnScreen = _always,
  }) : _isOnScreen = isOnScreen,
       super(const FastingInitial()) {
    on<FastingLoadRequested>(_onLoad);
    on<FastingWarningAcknowledged>(_onAcknowledged);
    on<FastingStartRequested>(_onStart);
    on<FastingCancelRequested>(_onCancel);
    on<FastingTicked>(_onTick);
  }

  static bool _always() => true;

  /// False while the app is in the background or the phone is locked.
  static bool appIsOnScreen() =>
      switch (WidgetsBinding.instance.lifecycleState) {
        AppLifecycleState.hidden ||
        AppLifecycleState.paused ||
        AppLifecycleState.detached => false,
        // Null until the platform has said so for the first time.
        AppLifecycleState.inactive || AppLifecycleState.resumed || null => true,
      };

  Future<void> _onLoad(
    FastingLoadRequested event,
    Emitter<FastingState> emit,
  ) async {
    final loadedOn = ProfileStamp.now();
    final config = await _getConfig.getConfig();
    if (!config.fastingWarningAcknowledged) {
      _loadedOn = loadedOn;
      emit(const FastingWarningRequired());
      return;
    }
    _storesCompletion = event.storesCompletion;
    await _emitFromCurrentSession(emit);
  }

  Future<void> _onAcknowledged(
    FastingWarningAcknowledged event,
    Emitter<FastingState> emit,
  ) async {
    if (!_showsActiveProfile) return;
    await _acknowledge();
    await _emitFromCurrentSession(emit);
  }

  Future<void> _emitFromCurrentSession(Emitter<FastingState> emit) async {
    final loadedOn = ProfileStamp.now();
    final active = await _getActive();
    _loadedOn = loadedOn;
    if (active == null) {
      _ticker?.cancel();
      emit(const FastingIdle());
      return;
    }
    final loaded = FastingActive(session: active, now: DateTime.now());
    if (loaded.hasReachedTarget) {
      await _finish(active, emit);
      return;
    }
    emit(loaded);
    _startTicker();
  }

  /// Shows [session] as finished, and stores that unless this bloc only
  /// announces it. If storing fails the session stays open, so it is shown,
  /// and stored, the next time.
  Future<void> _finish(
    FastingSessionEntity session,
    Emitter<FastingState> emit,
  ) async {
    _ticker?.cancel();
    emit(FastingCompleted(session.copyWith(completedAt: session.targetEnd)));
    // After a profile switch the fast ends when its own profile is opened again.
    if (!_storesCompletion || !_showsActiveProfile) return;
    try {
      await _complete(session);
    } catch (error, stackTrace) {
      _log.warning('Could not store the finished fast', error, stackTrace);
    }
  }

  Future<void> _onStart(
    FastingStartRequested event,
    Emitter<FastingState> emit,
  ) async {
    if (!_showsActiveProfile) return;
    final session = await _start(
      targetDurationMinutes: event.targetDurationMinutes,
    );
    emit(FastingActive(session: session, now: DateTime.now()));
    _startTicker();
  }

  Future<void> _onCancel(
    FastingCancelRequested event,
    Emitter<FastingState> emit,
  ) async {
    final current = state;
    if (current is! FastingActive) return;
    _ticker?.cancel();
    if (!_showsActiveProfile) return;
    await _cancel(current.session);
    emit(const FastingIdle());
  }

  Future<void> _onTick(FastingTicked event, Emitter<FastingState> emit) async {
    final current = state;
    if (current is! FastingActive) return;
    final updated = FastingActive(session: current.session, now: event.now);
    if (updated.hasReachedTarget) {
      // Left to the first tick after the app is back.
      if (!_isOnScreen()) return;
      await _finish(current.session, emit);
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
