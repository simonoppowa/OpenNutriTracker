import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/home/presentation/widgets/quick_water_widget.dart';
import 'package:opennutritracker/features/home/presentation/widgets/quick_weight_widget.dart';

/// The weight chip and the water button, under the dashboard so that a thumb
/// reaches them (#530). Water takes the width the weight chip leaves.
class QuickLogRow extends StatelessWidget {
  /// Text size, relative to the default, above which water moves to a line of
  /// its own instead of shrinking beside the weight chip.
  static const double _maxSideBySideTextScale = 1.15;

  final double weightKg;
  final BodyWeightUnit bodyWeightUnit;
  final int waterMlToday;
  final int waterGoalMl;
  final bool usesImperialUnits;

  const QuickLogRow({
    super.key,
    required this.weightKg,
    required this.bodyWeightUnit,
    required this.waterMlToday,
    required this.waterGoalMl,
    required this.usesImperialUnits,
  });

  @override
  Widget build(BuildContext context) {
    final weight = QuickWeightWidget(
      weightKg: weightKg,
      bodyWeightUnit: bodyWeightUnit,
    );
    final water = QuickWaterWidget(
      waterMlToday: waterMlToday,
      waterGoalMl: waterGoalMl,
      usesImperialUnits: usesImperialUnits,
    );
    final fontSize = Theme.of(context).textTheme.labelLarge?.fontSize ?? 14;
    final textScale =
        MediaQuery.textScalerOf(context).scale(fontSize) / fontSize;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Dimens.spacing16,
        Dimens.spacing8,
        Dimens.spacing16,
        Dimens.spacing4,
      ),
      child: textScale > _maxSideBySideTextScale
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                weight,
                const SizedBox(height: Dimens.spacing8),
                SizedBox(width: double.infinity, child: water),
              ],
            )
          : Row(
              children: [
                weight,
                const SizedBox(width: Dimens.spacing12),
                Expanded(child: water),
              ],
            ),
    );
  }
}
