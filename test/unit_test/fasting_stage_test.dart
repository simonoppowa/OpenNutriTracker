import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_plan_entity.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_stage_entity.dart';

void main() {
  group('FastingStageEntity', () {
    test('stageForElapsed maps hour thresholds accurately', () {
      expect(
        FastingStageEntity.stageForElapsed(const Duration(hours: 0)).type,
        FastingStageType.digesting,
      );
      expect(
        FastingStageEntity.stageForElapsed(const Duration(hours: 4)).type,
        FastingStageType.bloodSugarDrop,
      );
      expect(
        FastingStageEntity.stageForElapsed(const Duration(hours: 12)).type,
        FastingStageType.fatBurning,
      );
      expect(
        FastingStageEntity.stageForElapsed(const Duration(hours: 16)).type,
        FastingStageType.ketosis,
      );
      expect(
        FastingStageEntity.stageForElapsed(const Duration(hours: 24)).type,
        FastingStageType.autophagy,
      );
      expect(
        FastingStageEntity.stageForElapsed(const Duration(hours: 48)).type,
        FastingStageType.deepRenewal,
      );
    });

    test('progressAt computes fraction within stage bounds', () {
      const fatBurning = FastingStageEntity(
        type: FastingStageType.fatBurning,
        startHour: 12,
        endHour: 16,
      );
      expect(fatBurning.progressAt(const Duration(hours: 10)), 0.0);
      expect(fatBurning.progressAt(const Duration(hours: 14)), 0.5);
      expect(fatBurning.progressAt(const Duration(hours: 18)), 1.0);
    });
  });

  group('FastingPlanEntity', () {
    test('byId resolves preset plans and returns null for unknown', () {
      final plan = FastingPlanEntity.byId('16_8');
      expect(plan, isNotNull);
      expect(plan!.fastHours, 16);
      expect(plan.eatHours, 8);
      expect(plan.ratioLabel, '16:8');
      expect(plan.targetMinutes, 960);

      expect(FastingPlanEntity.byId('unknown'), isNull);
      expect(FastingPlanEntity.byId(null), isNull);
    });
  });
}
