import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';
import 'package:opennutritracker/features/trends/domain/entity/nutrient_day_entity.dart';
import 'package:opennutritracker/features/trends/domain/entity/trends_nutrient.dart';
import 'package:opennutritracker/features/trends/domain/usecase/get_nutrient_days_usecase.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';

// #1507: how the Trends bloc loads the nutrient chart, and what happens when
// loads overlap or the entries cannot be read.

class _TrackedDays extends Fake implements GetTrackedDayUsecase {
  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async => [];
}

class _Weights extends Fake implements GetWeightLogUsecase {
  @override
  Future<List<WeightLogEntity>> getAllEntries() async => [];
}

class _Users extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async => UserEntity(
    birthday: DateTime(1990, 1, 1),
    heightCM: 175,
    weightKG: 75,
    gender: UserGenderEntity.female,
    goal: UserWeightGoalEntity.maintainWeight,
    pal: UserPALEntity.active,
  );
}

class _Config extends Fake implements GetConfigUsecase {
  bool showMicronutrients = false;
  Map<String, bool> visibility = const {};

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    dayStartOffsetHours: 4,
    dayStartOffsetMinutes: 30,
    showMicronutrients: showMicronutrients,
    nutrientPanelVisibility: visibility,
  );
}

class _Water extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getAllEntries() async => [];
}

/// Holds each read until the test answers it, so the test decides which load
/// finishes first.
class _GatedNutrientDays extends Fake implements GetNutrientDaysUsecase {
  final List<Completer<Map<String, NutrientDayEntity>>> reads = [];
  final List<int> offsets = [];

  @override
  Future<Map<String, NutrientDayEntity>> getNutrientDays(int offset) {
    offsets.add(offset);
    reads.add(Completer());
    return reads.last.future;
  }
}

void main() {
  late _Config config;
  late _GatedNutrientDays nutrientDays;
  late TrendsBloc bloc;

  setUp(() {
    config = _Config();
    nutrientDays = _GatedNutrientDays();
    bloc = TrendsBloc(
      _TrackedDays(),
      _Weights(),
      _Users(),
      config,
      _Water(),
      getNutrientDaysUsecase: nutrientDays,
    );
  });

  tearDown(() => bloc.close());

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<TrendsLoaded> load() async {
    bloc.add(const LoadTrendsEvent());
    await settle();
    nutrientDays.reads.last.complete({});
    await settle();
    return bloc.state as TrendsLoaded;
  }

  test('reads the days at the configured day start', () async {
    await load();
    expect(nutrientDays.offsets, [4 * 60 + 30]);
  });

  test('a slow load does not replace the range picked after it', () async {
    bloc.add(const LoadTrendsEvent(rangeDays: 0));
    await settle();
    bloc.add(const LoadTrendsEvent(rangeDays: 30));
    await settle();
    expect(nutrientDays.reads, hasLength(2));

    nutrientDays.reads[1].complete({});
    await settle();
    expect((bloc.state as TrendsLoaded).rangeDays, 30);

    nutrientDays.reads[0].complete({});
    await settle();
    expect((bloc.state as TrendsLoaded).rangeDays, 30);
  });

  test('entries that cannot be read leave the other cards alone', () async {
    bloc.add(const LoadTrendsEvent());
    await settle();
    nutrientDays.reads.last.completeError(Exception('box closed'));
    await settle();

    final failed = bloc.state as TrendsLoaded;
    expect(failed.nutrientDays, isNull);
    expect(failed.nutrients, isNotEmpty);

    expect((await load()).nutrientDays, isEmpty, reason: 'the next load works');
  });

  const macros = [
    TrendsNutrient.carbs,
    TrendsNutrient.fat,
    TrendsNutrient.protein,
  ];

  test('offers the macros and the Diary panel nutrients by default', () async {
    final nutrients = (await load()).nutrients;

    expect(nutrients.take(3), macros);
    expect(
      nutrients.skip(3).map((n) => n.key).toSet(),
      NutrientPanelKeys.all.toSet(),
    );
  });

  test('a nutrient hidden from the Diary panel is not offered', () async {
    config.visibility = {
      NutrientPanelKeys.iron: false,
      NutrientPanelKeys.fiber: true,
    };
    final nutrients = (await load()).nutrients;

    expect(nutrients, isNot(contains(TrendsNutrient.iron)));
    expect(nutrients, contains(TrendsNutrient.fiber));
  });

  test('"Show Micronutrients" adds the ones the panel does not have', () async {
    config.showMicronutrients = true;
    expect((await load()).nutrients, TrendsNutrient.values);
  });

  test('the macros stay with everything else hidden', () async {
    config.visibility = {for (final key in NutrientPanelKeys.all) key: false};
    expect((await load()).nutrients, macros);
  });
}
