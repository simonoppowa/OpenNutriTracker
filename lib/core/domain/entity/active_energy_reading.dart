import 'package:equatable/equatable.dart';

/// Why a day has no usable active energy, so that its calorie goal goes by
/// the activity level instead (#1756).
enum ActiveEnergyFallback {
  /// Not an iPhone or iPad.
  unavailable,

  /// Apple Health answered with nothing. Permission refused, permission
  /// taken away later, and nothing ever recorded look the same: iOS does
  /// not tell an app which of them it is.
  noData,

  /// Apple Health answered with an error.
  readFailed,

  /// A total no person burns in a day, or not a number.
  implausible,

  /// The user hasn't entered what the resting energy is worked out from
  /// (#1754). Not a reading: the goal calculation finds it.
  noBodyData,
}

/// What Apple Health says about the active energy of one day (#1756).
class ActiveEnergyReading extends Equatable {
  /// The merged total so far, null when [fallback] says why there is none.
  final double? kcal;
  final ActiveEnergyFallback? fallback;

  const ActiveEnergyReading.measured(double this.kcal) : fallback = null;

  const ActiveEnergyReading.missing(ActiveEnergyFallback this.fallback)
    : kcal = null;

  @override
  List<Object?> get props => [kcal, fallback];
}
