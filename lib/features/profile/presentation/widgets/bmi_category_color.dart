import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';

extension BmiCategoryColor on UserNutritionalStatus {
  /// The fixed colour of this category (#522). It is read from the built-in
  /// palettes and not from the theme's `primary`, which carries the user's
  /// accent. The three obesity classes share the error red; their names tell
  /// them apart, so wherever this colour shows, [getName] is there too or one
  /// labelled tap away (#1753).
  Color getColor(Brightness brightness) {
    final (light, dark) = switch (this) {
      UserNutritionalStatus.underWeight => _blue,
      UserNutritionalStatus.normalWeight => (
        AppPalette.light.accent,
        AppPalette.dark.accent,
      ),
      UserNutritionalStatus.preObesity => _amber,
      UserNutritionalStatus.obesityClassI ||
      UserNutritionalStatus.obesityClassII ||
      UserNutritionalStatus.obesityClassIII => (
        AppPalette.light.colorScheme.error,
        AppPalette.dark.colorScheme.error,
      ),
    };
    return brightness == Brightness.dark ? dark : light;
  }
}

// Light and dark shade. Only BMI uses these two; the amber is not tied to the
// carbs colour it happens to match.
const _blue = (Color(0xFF2F6FB0), Color(0xFF7FB6F0));
const _amber = (Color(0xFFB87410), Color(0xFFF2B45A));
