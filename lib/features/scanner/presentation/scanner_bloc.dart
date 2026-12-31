import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/scanner/data/product_not_found_exception.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/features/scanner/util/lookup_failure.dart';

part 'scanner_event.dart';

part 'scanner_state.dart';

class ScannerBloc extends Bloc<ScannerEvent, ScannerState> {
  final SearchProductByBarcodeUseCase _searchProductUseCase;
  final GetConfigUsecase _getConfigUsecase;

  /// How many lookups were asked for. They run side by side, since a code can
  /// be typed while the camera's lookup is still running, and only the answer
  /// to the last one counts.
  int _lookups = 0;

  ScannerBloc(this._searchProductUseCase, this._getConfigUsecase)
      : super(ScannerInitial()) {
    on<ScannerLoadProductEvent>((event, emit) async {
      final lookup = ++_lookups;
      emit(const ScannerLoadingState());
      final usesImperialUnits = await _usesImperialUnitsOrMetric();
      if (lookup != _lookups) return;
      emit(ScannerLoadingState(usesImperialUnits: usesImperialUnits));

      try {
        final meal = await _searchProductUseCase.searchProductByBarcode(
          event.barcode,
        );
        final config = await _getConfigUsecase.getConfig();
        if (lookup != _lookups) return;
        emit(
          ScannerLoadedState(
            product: meal,
            usesImperialUnits: config.usesImperialFoodUnits,
          ),
        );
      } catch (exception) {
        if (lookup != _lookups) return;
        final type = exception is OffDisabledException
            ? ScannerFailedStateType.offDisabled
            : exception is ProductNotFoundException
            ? ScannerFailedStateType.productNotFound
            : isConnectionFailure(exception)
            ? ScannerFailedStateType.offline
            : ScannerFailedStateType.error;
        emit(ScannerFailedState(type, usesImperialUnits: usesImperialUnits));
      }
    });
  }

  /// The unit setting for the loading and failed states. A config failure
  /// here must not keep the screen on loading, so it falls back to metric.
  Future<bool> _usesImperialUnitsOrMetric() async {
    try {
      final config = await _getConfigUsecase.getConfig();
      return config.usesImperialFoodUnits;
    } catch (_) {
      return false;
    }
  }
}
