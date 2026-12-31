part of 'scanner_bloc.dart';

@immutable
abstract class ScannerState extends Equatable {
  const ScannerState();
}

class ScannerInitial extends ScannerState {
  @override
  List<Object> get props => [];
}

class ScannerLoadingState extends ScannerState {
  /// Read by the "keep for later" offer of a lookup that takes long.
  final bool usesImperialUnits;

  const ScannerLoadingState({this.usesImperialUnits = false});

  @override
  List<Object?> get props => [usesImperialUnits];
}

class ScannerLoadedState extends ScannerState {
  final MealEntity product;
  final bool usesImperialUnits;

  const ScannerLoadedState({
    required this.product,
    this.usesImperialUnits = false,
  });

  @override
  List<Object?> get props => [product, usesImperialUnits];
}

class ScannerFailedState extends ScannerState {
  final ScannerFailedStateType type;

  /// Read by the "keep for later" offer and the "create custom food" action.
  final bool usesImperialUnits;

  const ScannerFailedState(this.type, {this.usesImperialUnits = false});

  // The type has to be part of equality. `emit` drops a state equal to the
  // current one, so leaving it out means a scan that fails a different way
  // than the last one keeps showing the old message. Nothing hits that today
  // because a loading state always separates two failures, but it is a quiet
  // trap to leave lying in the way of the next person here.
  @override
  List<Object?> get props => [type, usesImperialUnits];
}

enum ScannerFailedStateType {
  productNotFound,

  /// Not among the user's own foods, and Open Food Facts is switched off, so
  /// nothing else was asked (#946).
  offDisabled,

  /// The request never got an answer: no connection, or one too slow.
  offline,

  /// Open Food Facts answered with an error, or with something unreadable.
  error,
}
