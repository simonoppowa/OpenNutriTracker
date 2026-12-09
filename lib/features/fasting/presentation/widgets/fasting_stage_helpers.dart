import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_plan_entity.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_stage_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Presentation helpers for metabolic body stages, plans, and moods.
class FastingUiHelpers {
  static const List<String> moodKeys = [
    'great',
    'good',
    'okay',
    'tired',
    'hungry',
  ];

  static String stageTitle(S l10n, FastingStageType type) {
    return switch (type) {
      FastingStageType.digesting => l10n.fastingStageDigestingTitle,
      FastingStageType.bloodSugarDrop => l10n.fastingStageBloodSugarTitle,
      FastingStageType.fatBurning => l10n.fastingStageFatBurningTitle,
      FastingStageType.ketosis => l10n.fastingStageKetosisTitle,
      FastingStageType.autophagy => l10n.fastingStageAutophagyTitle,
      FastingStageType.deepRenewal => l10n.fastingStageDeepRenewalTitle,
    };
  }

  static String stageDescription(S l10n, FastingStageType type) {
    return switch (type) {
      FastingStageType.digesting => l10n.fastingStageDigestingDesc,
      FastingStageType.bloodSugarDrop => l10n.fastingStageBloodSugarDesc,
      FastingStageType.fatBurning => l10n.fastingStageFatBurningDesc,
      FastingStageType.ketosis => l10n.fastingStageKetosisDesc,
      FastingStageType.autophagy => l10n.fastingStageAutophagyDesc,
      FastingStageType.deepRenewal => l10n.fastingStageDeepRenewalDesc,
    };
  }

  static IconData stageIcon(FastingStageType type) {
    return switch (type) {
      FastingStageType.digesting => Icons.restaurant_outlined,
      FastingStageType.bloodSugarDrop => Icons.trending_down_rounded,
      FastingStageType.fatBurning => Icons.local_fire_department_outlined,
      FastingStageType.ketosis => Icons.bolt_rounded,
      FastingStageType.autophagy => Icons.autorenew_rounded,
      FastingStageType.deepRenewal => Icons.spa_outlined,
    };
  }

  static Color stageColor(
    FastingStageType type,
    AppPalette palette,
    Color primary,
  ) {
    return switch (type) {
      FastingStageType.digesting => palette.textMuted,
      FastingStageType.bloodSugarDrop => palette.proteinColor,
      FastingStageType.fatBurning => palette.carbsColor,
      FastingStageType.ketosis => palette.fatColor,
      FastingStageType.autophagy => primary,
      FastingStageType.deepRenewal => primary,
    };
  }

  static String stageHoursLabel(S l10n, FastingStageEntity stage) {
    if (stage.endHour == null) {
      return l10n.fastingStageHoursFrom(stage.startHour);
    }
    return l10n.fastingStageHoursRange(stage.startHour, stage.endHour!);
  }

  static String planLevelLabel(S l10n, FastingPlanLevel level) {
    return switch (level) {
      FastingPlanLevel.beginner => l10n.fastingPlanLevelBeginner,
      FastingPlanLevel.popular => l10n.fastingPlanLevelPopular,
      FastingPlanLevel.advanced => l10n.fastingPlanLevelAdvanced,
      FastingPlanLevel.extended => l10n.fastingPlanLevelExtended,
    };
  }

  static String moodLabel(S l10n, String mood) {
    return switch (mood) {
      'great' => l10n.fastingMoodGreat,
      'good' => l10n.fastingMoodGood,
      'okay' => l10n.fastingMoodOkay,
      'tired' => l10n.fastingMoodTired,
      'hungry' => l10n.fastingMoodHungry,
      _ => mood,
    };
  }

  static IconData moodIcon(String mood) {
    return switch (mood) {
      'great' => Icons.sentiment_very_satisfied_rounded,
      'good' => Icons.sentiment_satisfied_rounded,
      'okay' => Icons.sentiment_neutral_rounded,
      'tired' => Icons.bedtime_outlined,
      'hungry' => Icons.lunch_dining_outlined,
      _ => Icons.sentiment_neutral_rounded,
    };
  }

  static String formatShortDuration(S l10n, Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60);
    return l10n.fastingDurationHoursMinutes(hours, minutes);
  }
}
