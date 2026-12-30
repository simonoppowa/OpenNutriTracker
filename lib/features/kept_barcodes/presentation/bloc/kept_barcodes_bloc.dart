import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/domain/entity/kept_barcode_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/kept_barcodes/util/look_up_pacer.dart';
import 'package:opennutritracker/features/scanner/data/product_not_found_exception.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/features/scanner/util/lookup_failure.dart';

part 'kept_barcodes_event.dart';

part 'kept_barcodes_state.dart';

/// The "look up later" list (#1692): the kept barcodes and what is known
/// about each.
///
/// Requests are made only while the list is open and the app in front, one
/// at a time, at [LookUpPacer]'s speed, and never for a code the device
/// already has. A run ends at the first sign that the next request would
/// fail too, so a list of 30 does not wait through 30 timeouts.
class KeptBarcodesBloc extends Bloc<KeptBarcodesEvent, KeptBarcodesState> {
  final _log = Logger('KeptBarcodesBloc');

  final KeptBarcodeRepository _repository;
  final SearchProductByBarcodeUseCase _search;
  final GetConfigUsecase _getConfig;
  final LookUpPacer _pacer;

  /// How long the list waits for one product. The request and its retries can
  /// take three minutes on a bad connection, with every other row behind it.
  /// An answer that comes later is still stored, and the next look finds it.
  final Duration lookUpTimeout;

  /// What the data source sends after a first request that failed.
  static const _retries = 2;

  /// Set by the screen; false while the app is in the background.
  bool isAppInFront = true;

  bool _isRunning = false;
  StreamSubscription<void>? _changes;

  KeptBarcodesBloc(
    this._repository,
    this._search,
    this._getConfig,
    this._pacer, {
    this.lookUpTimeout = const Duration(seconds: 30),
  }) : super(const KeptBarcodesState()) {
    on<RefreshKeptBarcodesEvent>((_, emit) => _refresh(emit));
    on<LookUpKeptBarcodesEvent>(_onLookUp);
    _changes = _repository.watch().listen((_) {
      if (!isClosed) add(const RefreshKeptBarcodesEvent());
    });
  }

  Future<void> remove(KeptBarcodeEntity barcode) =>
      _repository.remove(barcode.id);

  /// Re-reads the rows and what the device has stored for them. That goes
  /// for a found food too: it can have been corrected since.
  Future<void> _refresh(Emitter<KeptBarcodesState> emit) async {
    final stored = <String, MealEntity>{};
    for (final code in {for (final b in _repository.getAll()) b.barcode}) {
      try {
        final meal = await _search.findStored(code);
        if (meal != null) stored[code] = meal;
      } catch (error, stackTrace) {
        _log.warning('Could not read what is stored', error, stackTrace);
      }
    }
    if (emit.isDone) return;
    // Read after the wait: rows and look-ups can have changed meanwhile.
    final barcodes = _repository.getAll();
    final lookUps = {
      for (final barcode in barcodes)
        barcode.barcode: switch (stored[barcode.barcode]) {
          null => state.lookUpOf(barcode),
          final meal => KeptLookUp(KeptLookUpStatus.found, meal),
        },
    };
    emit(state.copyWith(isLoaded: true, barcodes: barcodes, lookUps: lookUps));
  }

  Future<void> _onLookUp(
    LookUpKeptBarcodesEvent event,
    Emitter<KeptBarcodesState> emit,
  ) async {
    if (_isRunning) return;
    _isRunning = true;
    try {
      emit(state.copyWith(problem: () => null));
      await _loadSettings(emit);
      if (emit.isDone) return;
      await _refresh(emit);
      if (emit.isDone) return;
      if (event.retry) {
        emit(
          state.copyWith(
            lookUps: {
              for (final MapEntry(:key, :value) in state.lookUps.entries)
                key: value.status == KeptLookUpStatus.found
                    ? value
                    : KeptLookUp.waiting,
            },
          ),
        );
      }
      await _run(emit);
    } finally {
      _isRunning = false;
    }
  }

  /// A failure here costs the display units, not the list.
  Future<void> _loadSettings(Emitter<KeptBarcodesState> emit) async {
    try {
      final config = await _getConfig.getConfig();
      if (emit.isDone) return;
      emit(
        state.copyWith(
          usesImperialUnits: config.usesImperialFoodUnits,
          dayStartOffsetMinutes: config.dayStartOffsetTotalMinutes,
        ),
      );
    } catch (error, stackTrace) {
      _log.warning('Could not read the settings', error, stackTrace);
    }
  }

  Future<void> _run(Emitter<KeptBarcodesState> emit) async {
    while (!emit.isDone && isAppInFront) {
      // Asked afresh each time: rows can go, or turn up in the cache, while
      // a request is out.
      final code = state.barcodes
          .where((b) => state.lookUpOf(b).status == KeptLookUpStatus.waiting)
          .firstOrNull
          ?.barcode;
      if (code == null) return;

      final delay = _pacer.delay;
      if (delay > Duration.zero) {
        emit(state.copyWith(isPaced: true));
        await Future<void>.delayed(delay);
        if (emit.isDone) return;
        emit(state.copyWith(isPaced: false));
        continue;
      }

      _set(emit, code, const KeptLookUp(KeptLookUpStatus.lookingUp));
      _pacer.record();
      KeptLookUp result;
      KeptLookUpProblem? problem;
      try {
        final meal = await _search
            .searchProductByBarcode(code)
            .timeout(lookUpTimeout);
        result = KeptLookUp(KeptLookUpStatus.found, meal);
      } on ProductNotFoundException {
        result = const KeptLookUp(KeptLookUpStatus.notFound);
      } catch (error, stackTrace) {
        problem = isConnectionFailure(error)
            ? KeptLookUpProblem.offline
            : isServerFailure(error)
            ? KeptLookUpProblem.server
            : null;
        result = problem == null
            ? const KeptLookUp(KeptLookUpStatus.failed)
            : KeptLookUp.waiting;
        // Offline, the retries never got to Open Food Facts.
        if (problem != KeptLookUpProblem.offline) _pacer.record(_retries);
        if (problem == null) {
          _log.warning('Could not read the product $code', error, stackTrace);
        }
      }
      if (emit.isDone) return;
      _set(emit, code, result);
      if (problem != null) {
        emit(state.copyWith(problem: () => problem));
        return;
      }
    }
  }

  void _set(Emitter<KeptBarcodesState> emit, String code, KeptLookUp lookUp) {
    // Its rows were removed meanwhile.
    if (!state.lookUps.containsKey(code)) return;
    emit(state.copyWith(lookUps: {...state.lookUps, code: lookUp}));
  }

  @override
  Future<void> close() async {
    // Before anything is awaited: the emitters count as done only later, and
    // a run would get one more request out until then.
    isAppInFront = false;
    await _changes?.cancel();
    return super.close();
  }
}
