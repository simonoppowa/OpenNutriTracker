import 'package:equatable/equatable.dart';

/// How many entries the Diary lists on one day, and how many of them carry a
/// value for each figure (#1507).
///
/// The day's totals cannot tell these apart: a food without a protein value
/// adds 0 g, and so does one measured at 0 g.
class LoggedDayEntity extends Equatable {
  final int entries;
  final int withEnergy;
  final int withCarbs;
  final int withFat;
  final int withProtein;

  const LoggedDayEntity({
    required this.entries,
    required this.withEnergy,
    required this.withCarbs,
    required this.withFat,
    required this.withProtein,
  });

  @override
  List<Object?> get props => [
    entries,
    withEnergy,
    withCarbs,
    withFat,
    withProtein,
  ];
}
