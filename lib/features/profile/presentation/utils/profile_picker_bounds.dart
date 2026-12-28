import 'dart:math';

const _heightRangeCm = 100.0;
const _heightRangeFt = 10.0;
const _heightStepsPerCm = 2; // steps of 0.5 cm
const _heightStepsPerFt = 20; // steps of 0.05 ft
const _weightRangeKg = 50.0;
const _weightRangeLbs = 100.0;
const _weightStepsPerKg = 10; // steps of 0.1 kg
const _weightStepsPerLb = 5; // steps of 0.2 lb
const _minHeight = 1.0;
const _minWeight = 1.0;
const _maxHeightCm = 457.0; // ~15 ft, well above any recorded human height
const _maxHeightFt = 15.0;

double absoluteMaxHeight(bool usesImperialUnits) =>
    usesImperialUnits ? _maxHeightFt : _maxHeightCm;

/// How far a ruler goes to each side of [value].
///
/// The ruler has no start value, it opens on the middle of its range. So where
/// [minimum] cuts off the lower side, the upper side gets as short. Whole
/// steps only, so that the values stay one step apart. 0 when [value] is too
/// low to have a lower side at all.
double _reach(double value, double minimum, double range, int stepsPerUnit) {
  final reach = min(range, max(0.0, value - minimum));
  return (reach * stepsPerUnit).floor() / stepsPerUnit;
}

int _heightStepsPerUnit(bool usesImperialUnits) =>
    usesImperialUnits ? _heightStepsPerFt : _heightStepsPerCm;

double _heightReach(double userHeight, bool usesImperialUnits) => _reach(
  userHeight,
  _minHeight,
  usesImperialUnits ? _heightRangeFt : _heightRangeCm,
  _heightStepsPerUnit(usesImperialUnits),
);

double minSelectableHeight(double userHeight, bool usesImperialUnits) {
  final reach = _heightReach(userHeight, usesImperialUnits);
  return reach == 0 ? _minHeight : userHeight - reach;
}

double maxSelectableHeight(double userHeight, bool usesImperialUnits) {
  final range = usesImperialUnits ? _heightRangeFt : _heightRangeCm;
  final reach = _heightReach(userHeight, usesImperialUnits);
  return reach == 0 ? _minHeight + range : userHeight + reach;
}

/// The number of steps between [minSelectableHeight] and
/// [maxSelectableHeight].
int heightDivisions(double userHeight, bool usesImperialUnits) {
  final range =
      maxSelectableHeight(userHeight, usesImperialUnits) -
      minSelectableHeight(userHeight, usesImperialUnits);
  return (range * _heightStepsPerUnit(usesImperialUnits)).round();
}

double clampHeightSelection(double selectedHeight, double minHeight) {
  return max(minHeight, selectedHeight);
}

int _weightStepsPerUnit(bool usesImperialUnits) =>
    usesImperialUnits ? _weightStepsPerLb : _weightStepsPerKg;

double _weightReach(double userWeight, bool usesImperialUnits) => _reach(
  userWeight,
  _minWeight,
  usesImperialUnits ? _weightRangeLbs : _weightRangeKg,
  _weightStepsPerUnit(usesImperialUnits),
);

double minSelectableWeight(double userWeight, bool usesImperialUnits) {
  final reach = _weightReach(userWeight, usesImperialUnits);
  return reach == 0 ? _minWeight : userWeight - reach;
}

double maxSelectableWeight(double userWeight, bool usesImperialUnits) {
  final range = usesImperialUnits ? _weightRangeLbs : _weightRangeKg;
  final reach = _weightReach(userWeight, usesImperialUnits);
  return reach == 0 ? _minWeight + range : userWeight + reach;
}

/// The number of steps between [minSelectableWeight] and
/// [maxSelectableWeight].
int weightDivisions(double userWeight, bool usesImperialUnits) {
  final range =
      maxSelectableWeight(userWeight, usesImperialUnits) -
      minSelectableWeight(userWeight, usesImperialUnits);
  return (range * _weightStepsPerUnit(usesImperialUnits)).round();
}

double clampWeightSelection(double selectedWeight, double minWeight) {
  return max(minWeight, selectedWeight);
}
