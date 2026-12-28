import 'dart:math' as math;
import 'dart:ui';

/// WCAG 2.x contrast ratio, computed here rather than borrowed from the app so
/// that a test checks the formula and not the code under test.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}
