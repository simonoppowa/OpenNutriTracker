import 'package:flutter/material.dart';

/// The app's own green before the accent became a choice (#523): the `primary`
/// pair of the colour scheme set in b8f90978 and replaced in f0ebc845. Dark
/// mode had its own lighter shade. The light one is what gets stored;
/// [resolveAccentColor] swaps in the dark one.
const Color originalGreen = Color(0xFF006E2B);
const Color originalGreenDark = Color(0xFF33E36A);

/// The colour a stored accent is drawn in under [brightness]. Every accent is
/// one colour for both modes, except [originalGreen], which is a pair.
Color resolveAccentColor(int argb, Brightness brightness) {
  final color = Color(argb);
  return color == originalGreen && brightness == Brightness.dark
      ? originalGreenDark
      : color;
}

/// Sixteen hand-picked accent colours that span the wheel and read well as
/// circular swatches, then the app's original green. Shared by the Settings
/// accent-colour screen and the onboarding "Other options" page. Draw them
/// through [resolveAccentColor].
const List<Color> accentPresetColors = <Color>[
  Color(0xFFE53935), // red
  Color(0xFFFF6F61), // coral
  Color(0xFFFB8C00), // orange
  Color(0xFFFFB300), // amber
  Color(0xFFFDD835), // yellow
  Color(0xFFC0CA33), // chartreuse
  Color(0xFF7CB342), // lime
  Color(0xFF43A047), // green
  Color(0xFF00897B), // teal
  Color(0xFF00ACC1), // cyan
  Color(0xFF039BE5), // sky
  Color(0xFF1E88E5), // blue
  Color(0xFF3949AB), // indigo
  Color(0xFF8E24AA), // violet
  Color(0xFFD81B60), // magenta
  Color(0xFFEC407A), // pink
  originalGreen,
];
