class WaistToHeightCalc {
  /// Waist circumference divided by height, both in cm (#1629). Null when
  /// there is no measurement yet, or no height to divide by.
  static double? getRatio({
    required double? waistCm,
    required double? heightCm,
  }) {
    if (waistCm == null || heightCm == null || !(heightCm > 0)) return null;
    final ratio = waistCm / heightCm;
    return ratio.isFinite && ratio > 0 ? ratio : null;
  }
}
