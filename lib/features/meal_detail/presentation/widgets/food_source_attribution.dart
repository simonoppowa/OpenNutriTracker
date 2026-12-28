import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';

/// The statement a food database's licence asks for, shown under the link to
/// that database. Nothing for a source without one.
class FoodSourceAttribution extends StatelessWidget {
  /// Backend food_source.code; null for OFF and custom meals.
  final String? backendSource;

  const FoodSourceAttribution({super.key, required this.backendSource});

  @override
  Widget build(BuildContext context) {
    final statement = SPConst.foodSourceAttributions[backendSource];
    if (statement == null) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Text(
        statement,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: palette.textMuted,
          fontStyle: FontStyle.italic,
        ),
      ),
    );
  }
}
