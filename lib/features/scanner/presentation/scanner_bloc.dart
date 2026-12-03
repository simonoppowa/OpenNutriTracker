import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/scanner/data/product_not_found_exception.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';

part 'scanner_event.dart';

part 'scanner_state.dart';

class ScannerBloc extends Bloc<ScannerEvent, ScannerState> {
  final SearchProductByBarcodeUseCase _searchProductUseCase;
  final GetConfigUsecase _getConfigUsecase;

  ScannerBloc(this._searchProductUseCase, this._getConfigUsecase)
      : super(ScannerInitial()) {
    on<ScannerLoadProductEvent>((event, emit) async {
      emit(ScannerLoadingState());

      try {
        final meal = await _searchProductUseCase.searchProductByBarcode(
          event.barcode,
        );
        final config = await _getConfigUsecase.getConfig();
        emit(
          ScannerLoadedState(
            product: meal,
            usesImperialUnits: config.usesImperialFoodUnits,
          ),
        );
      } catch (exception) {
        if (exception is ProductNotFoundException) {
          emit(
            ScannerFailedState(
              ScannerFailedStateType.productNotFound,
              usesImperialUnits: await _usesImperialUnitsOrMetric(),
            ),
          );
        } else {
          emit(const ScannerFailedState(ScannerFailedStateType.error));
        }
      }
    });
  }

  /// The unit setting for the not-found state. A config failure here must
  /// not keep the screen on loading, so it falls back to metric.
  Future<bool> _usesImperialUnitsOrMetric() async {
    try {
      final config = await _getConfigUsecase.getConfig();
      return config.usesImperialFoodUnits;
    } catch (_) {
      return false;
    }
  }
}
