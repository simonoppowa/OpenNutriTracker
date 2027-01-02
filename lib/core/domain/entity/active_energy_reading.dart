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

/// The last [ActiveEnergyReading], with the day it was read for (#1756).
class ActiveEnergyOfDay extends Equatable {
  /// The logical day, as `yyyy-MM-dd`.
  final String day;

  /// The "Day starts at" that [day] was read with. Another one makes it a day
  /// of other hours.
  final int dayStartMinutes;
  final ActiveEnergyReading reading;

  const ActiveEnergyOfDay({
    required this.day,
    required this.dayStartMinutes,
    required this.reading,
  });

  /// Reads [toStored] back. Null when nothing usable is stored.
  static ActiveEnergyOfDay? fromStored(Map<String, String>? stored) {
    final day = stored?['day'];
    final dayStartMinutes = int.tryParse(stored?['dayStart'] ?? '');
    if (stored == null || day == null || dayStartMinutes == null) return null;
    final kcal = double.tryParse(stored['kcal'] ?? '');
    final fallback = ActiveEnergyFallback.values
        .asNameMap()[stored['fallback']];
    final ActiveEnergyReading reading;
    if (fallback != null) {
      reading = ActiveEnergyReading.missing(fallback);
    } else if (kcal != null && kcal.isFinite) {
      reading = ActiveEnergyReading.measured(kcal);
    } else {
      return null;
    }
    return ActiveEnergyOfDay(
      day: day,
      dayStartMinutes: dayStartMinutes,
      reading: reading,
    );
  }

  Map<String, String> toStored() => {
    'day': day,
    'dayStart': '$dayStartMinutes',
    'kcal': ?reading.kcal?.toString(),
    'fallback': ?reading.fallback?.name,
  };

  @override
  List<Object?> get props => [day, dayStartMinutes, reading];
}
