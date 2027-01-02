// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'config_dbo.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class ConfigDBOAdapter extends TypeAdapter<ConfigDBO> {
  @override
  final typeId = 13;

  @override
  ConfigDBO read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return ConfigDBO(
        fields[0] as bool,
        fields[1] as bool,
        fields[2] as bool,
        fields[3] as AppThemeDBO,
        usesImperialUnits: fields[4] == null ? false : fields[4] as bool?,
        userKcalAdjustment: (fields[5] as num?)?.toDouble(),
        showActivityTracking: fields[9] as bool?,
        showMealMacros: fields[14] as bool?,
        notificationsEnabled: fields[10] as bool?,
        notificationHour: (fields[11] as num?)?.toInt(),
        notificationMinute: (fields[12] as num?)?.toInt(),
        selectedLocale: fields[13] as String?,
        showMicronutrients: fields[15] as bool?,
        usesKilojoules: fields[16] as bool?,
        mealKcalSharesPct: (fields[17] as Map?)?.cast<String, int>(),
        customMealFormMode: fields[18] as String?,
        dayStartOffsetHours: (fields[19] as num?)?.toInt(),
        diarySortPreferences: (fields[21] as Map?)?.cast<String, int>(),
        nutrientPanelVisibility: (fields[22] as Map?)?.cast<String, bool>(),
        dayStartOffsetMinutes: (fields[23] as num?)?.toInt(),
        dailyWaterGoalMl: (fields[24] as num?)?.toInt(),
        fastingWarningAcknowledged: fields[25] as bool?,
        useMaterialYou: fields[20] as bool?,
        accentColor: (fields[26] as num?)?.toInt(),
        scannerPortraitLock: fields[27] as bool?,
        usesImperialFoodUnits: fields[28] as bool?,
        usesImperialHeightUnits: fields[29] as bool?,
        bodyWeightUnitIndex: (fields[30] as num?)?.toInt(),
        foodSourceToggles: (fields[31] as Map?)?.cast<String, bool>(),
        isDemoData: fields[32] as bool?,
        healthImportEnabled: fields[33] as bool?,
        healthWorkoutKcalMultiplier: (fields[34] as num?)?.toDouble(),
        healthLastImportAt: fields[35] as DateTime?,
        healthDeletedExternalIds: (fields[36] as List?)?.cast<String>(),
        policyNoticeRevisionSeen: (fields[37] as num?)?.toInt(),
        healthDeletedWorkouts: (fields[38] as Map?)?.cast<String, DateTime>(),
        defaultToRawFoodUnits: fields[39] as bool?,
        trackedDaysOffsetMinutes: (fields[40] as num?)?.toInt(),
        localeSyncSeeded: fields[41] as bool?,
        hasLeftTip: fields[42] as bool?,
        extraMeals: (fields[56] as List?)?.cast<String>(),
        energyEquation: fields[63] as String?,
        showMealKcalTargets: fields[55] as bool?,
        trendsChartOrder: (fields[68] as List?)?.cast<dynamic>(),
        userFixedKcalGoal: (fields[43] as num?)?.toDouble(),
        userMacroGoalsInGrams: fields[44] as bool?,
        userCarbGoalGrams: (fields[45] as num?)?.toDouble(),
        userProteinGoalGrams: (fields[46] as num?)?.toDouble(),
        userFatGoalGrams: (fields[47] as num?)?.toDouble(),
        weekdayKcalTargets: (fields[70] as Map?)?.cast<int, int>(),
        showBmiCard: fields[61] as bool?,
        reminderSkipsLoggedDays: fields[62] as bool?,
        userNutrientGoals: (fields[48] as Map?)?.cast<String, double>(),
        shareRecentFoods: fields[66] as bool?,
        compactLayout: fields[69] as bool?,
        customTrackersEnabled: fields[76] as bool?,
        autoExportFolder: fields[71] as String?,
        autoExportState: (fields[72] as Map?)?.cast<String, String>(),
        autoExportServer: fields[100] as String?,
        autoExportServerState: (fields[101] as Map?)?.cast<String, String>(),
        showEnergyAndMacros: fields[64] as bool?,
        dailyTotalsEnabled: fields[74] as bool?,
        dailyTotalsState: (fields[75] as Map?)?.cast<String, String>(),
        healthExportEnabled: fields[52] as bool?,
        healthLastExportAt: fields[53] as DateTime?,
        healthExportedDays: (fields[54] as Map?)?.cast<String, String>(),
        energyUnitIndex: (fields[79] as num?)?.toInt(),
      )
      ..userCarbGoalPct = (fields[6] as num?)?.toDouble()
      ..userProteinGoalPct = (fields[7] as num?)?.toDouble()
      ..userFatGoalPct = (fields[8] as num?)?.toDouble();
  }

  @override
  void write(BinaryWriter writer, ConfigDBO obj) {
    writer
      ..writeByte(70)
      ..writeByte(0)
      ..write(obj.hasAcceptedDisclaimer)
      ..writeByte(1)
      ..write(obj.hasAcceptedPolicy)
      ..writeByte(2)
      ..write(obj.hasAcceptedSendAnonymousData)
      ..writeByte(3)
      ..write(obj.selectedAppTheme)
      ..writeByte(4)
      ..write(obj.usesImperialUnits)
      ..writeByte(5)
      ..write(obj.userKcalAdjustment)
      ..writeByte(6)
      ..write(obj.userCarbGoalPct)
      ..writeByte(7)
      ..write(obj.userProteinGoalPct)
      ..writeByte(8)
      ..write(obj.userFatGoalPct)
      ..writeByte(9)
      ..write(obj.showActivityTracking)
      ..writeByte(10)
      ..write(obj.notificationsEnabled)
      ..writeByte(11)
      ..write(obj.notificationHour)
      ..writeByte(12)
      ..write(obj.notificationMinute)
      ..writeByte(13)
      ..write(obj.selectedLocale)
      ..writeByte(14)
      ..write(obj.showMealMacros)
      ..writeByte(15)
      ..write(obj.showMicronutrients)
      ..writeByte(16)
      ..write(obj.usesKilojoules)
      ..writeByte(17)
      ..write(obj.mealKcalSharesPct)
      ..writeByte(18)
      ..write(obj.customMealFormMode)
      ..writeByte(19)
      ..write(obj.dayStartOffsetHours)
      ..writeByte(20)
      ..write(obj.useMaterialYou)
      ..writeByte(21)
      ..write(obj.diarySortPreferences)
      ..writeByte(22)
      ..write(obj.nutrientPanelVisibility)
      ..writeByte(23)
      ..write(obj.dayStartOffsetMinutes)
      ..writeByte(24)
      ..write(obj.dailyWaterGoalMl)
      ..writeByte(25)
      ..write(obj.fastingWarningAcknowledged)
      ..writeByte(26)
      ..write(obj.accentColor)
      ..writeByte(27)
      ..write(obj.scannerPortraitLock)
      ..writeByte(28)
      ..write(obj.usesImperialFoodUnits)
      ..writeByte(29)
      ..write(obj.usesImperialHeightUnits)
      ..writeByte(30)
      ..write(obj.bodyWeightUnitIndex)
      ..writeByte(31)
      ..write(obj.foodSourceToggles)
      ..writeByte(32)
      ..write(obj.isDemoData)
      ..writeByte(33)
      ..write(obj.healthImportEnabled)
      ..writeByte(34)
      ..write(obj.healthWorkoutKcalMultiplier)
      ..writeByte(35)
      ..write(obj.healthLastImportAt)
      ..writeByte(36)
      ..write(obj.healthDeletedExternalIds)
      ..writeByte(37)
      ..write(obj.policyNoticeRevisionSeen)
      ..writeByte(38)
      ..write(obj.healthDeletedWorkouts)
      ..writeByte(39)
      ..write(obj.defaultToRawFoodUnits)
      ..writeByte(40)
      ..write(obj.trackedDaysOffsetMinutes)
      ..writeByte(41)
      ..write(obj.localeSyncSeeded)
      ..writeByte(42)
      ..write(obj.hasLeftTip)
      ..writeByte(43)
      ..write(obj.userFixedKcalGoal)
      ..writeByte(44)
      ..write(obj.userMacroGoalsInGrams)
      ..writeByte(45)
      ..write(obj.userCarbGoalGrams)
      ..writeByte(46)
      ..write(obj.userProteinGoalGrams)
      ..writeByte(47)
      ..write(obj.userFatGoalGrams)
      ..writeByte(48)
      ..write(obj.userNutrientGoals)
      ..writeByte(52)
      ..write(obj.healthExportEnabled)
      ..writeByte(53)
      ..write(obj.healthLastExportAt)
      ..writeByte(54)
      ..write(obj.healthExportedDays)
      ..writeByte(55)
      ..write(obj.showMealKcalTargets)
      ..writeByte(56)
      ..write(obj.extraMeals)
      ..writeByte(61)
      ..write(obj.showBmiCard)
      ..writeByte(62)
      ..write(obj.reminderSkipsLoggedDays)
      ..writeByte(63)
      ..write(obj.energyEquation)
      ..writeByte(64)
      ..write(obj.showEnergyAndMacros)
      ..writeByte(66)
      ..write(obj.shareRecentFoods)
      ..writeByte(68)
      ..write(obj.trendsChartOrder)
      ..writeByte(69)
      ..write(obj.compactLayout)
      ..writeByte(70)
      ..write(obj.weekdayKcalTargets)
      ..writeByte(71)
      ..write(obj.autoExportFolder)
      ..writeByte(72)
      ..write(obj.autoExportState)
      ..writeByte(74)
      ..write(obj.dailyTotalsEnabled)
      ..writeByte(75)
      ..write(obj.dailyTotalsState)
      ..writeByte(76)
      ..write(obj.customTrackersEnabled)
      ..writeByte(79)
      ..write(obj.energyUnitIndex)
      ..writeByte(100)
      ..write(obj.autoExportServer)
      ..writeByte(101)
      ..write(obj.autoExportServerState);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConfigDBOAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ConfigDBO _$ConfigDBOFromJson(Map<String, dynamic> json) =>
    ConfigDBO(
        json['hasAcceptedDisclaimer'] as bool,
        json['hasAcceptedPolicy'] as bool,
        json['hasAcceptedSendAnonymousData'] as bool,
        $enumDecode(_$AppThemeDBOEnumMap, json['selectedAppTheme']),
        usesImperialUnits: json['usesImperialUnits'] as bool? ?? false,
        userKcalAdjustment: (json['userKcalAdjustment'] as num?)?.toDouble(),
        showActivityTracking: json['showActivityTracking'] as bool?,
        showMealMacros: json['showMealMacros'] as bool?,
        notificationsEnabled: json['notificationsEnabled'] as bool?,
        notificationHour: (json['notificationHour'] as num?)?.toInt(),
        notificationMinute: (json['notificationMinute'] as num?)?.toInt(),
        selectedLocale: json['selectedLocale'] as String?,
        showMicronutrients: json['showMicronutrients'] as bool?,
        usesKilojoules: json['usesKilojoules'] as bool?,
        mealKcalSharesPct: (json['mealKcalSharesPct'] as Map<String, dynamic>?)
            ?.map((k, e) => MapEntry(k, (e as num).toInt())),
        customMealFormMode: json['customMealFormMode'] as String?,
        dayStartOffsetHours: (json['dayStartOffsetHours'] as num?)?.toInt(),
        diarySortPreferences:
            (json['diarySortPreferences'] as Map<String, dynamic>?)?.map(
              (k, e) => MapEntry(k, (e as num).toInt()),
            ),
        nutrientPanelVisibility:
            (json['nutrientPanelVisibility'] as Map<String, dynamic>?)?.map(
              (k, e) => MapEntry(k, e as bool),
            ),
        dayStartOffsetMinutes: (json['dayStartOffsetMinutes'] as num?)?.toInt(),
        dailyWaterGoalMl: (json['dailyWaterGoalMl'] as num?)?.toInt(),
        fastingWarningAcknowledged: json['fastingWarningAcknowledged'] as bool?,
        useMaterialYou: json['useMaterialYou'] as bool?,
        accentColor: (json['accentColor'] as num?)?.toInt(),
        scannerPortraitLock: json['scannerPortraitLock'] as bool?,
        usesImperialFoodUnits: json['usesImperialFoodUnits'] as bool?,
        usesImperialHeightUnits: json['usesImperialHeightUnits'] as bool?,
        bodyWeightUnitIndex: (json['bodyWeightUnitIndex'] as num?)?.toInt(),
        foodSourceToggles: (json['foodSourceToggles'] as Map<String, dynamic>?)
            ?.map((k, e) => MapEntry(k, e as bool)),
        isDemoData: json['isDemoData'] as bool?,
        healthImportEnabled: json['healthImportEnabled'] as bool?,
        healthWorkoutKcalMultiplier:
            (json['healthWorkoutKcalMultiplier'] as num?)?.toDouble(),
        healthLastImportAt: json['healthLastImportAt'] == null
            ? null
            : DateTime.parse(json['healthLastImportAt'] as String),
        healthDeletedExternalIds:
            (json['healthDeletedExternalIds'] as List<dynamic>?)
                ?.map((e) => e as String)
                .toList(),
        policyNoticeRevisionSeen: (json['policyNoticeRevisionSeen'] as num?)
            ?.toInt(),
        healthDeletedWorkouts:
            (json['healthDeletedWorkouts'] as Map<String, dynamic>?)?.map(
              (k, e) => MapEntry(k, DateTime.parse(e as String)),
            ),
        defaultToRawFoodUnits: json['defaultToRawFoodUnits'] as bool?,
        trackedDaysOffsetMinutes: (json['trackedDaysOffsetMinutes'] as num?)
            ?.toInt(),
        localeSyncSeeded: json['localeSyncSeeded'] as bool?,
        hasLeftTip: json['hasLeftTip'] as bool?,
        extraMeals: (json['extraMeals'] as List<dynamic>?)
            ?.map((e) => e as String)
            .toList(),
        energyEquation: json['energyEquation'] as String?,
        showMealKcalTargets: json['showMealKcalTargets'] as bool?,
        trendsChartOrder: json['trendsChartOrder'] as List<dynamic>?,
        userFixedKcalGoal: (json['userFixedKcalGoal'] as num?)?.toDouble(),
        userMacroGoalsInGrams: json['userMacroGoalsInGrams'] as bool?,
        userCarbGoalGrams: (json['userCarbGoalGrams'] as num?)?.toDouble(),
        userProteinGoalGrams: (json['userProteinGoalGrams'] as num?)
            ?.toDouble(),
        userFatGoalGrams: (json['userFatGoalGrams'] as num?)?.toDouble(),
        weekdayKcalTargets:
            (json['weekdayKcalTargets'] as Map<String, dynamic>?)?.map(
              (k, e) => MapEntry(int.parse(k), (e as num).toInt()),
            ),
        showBmiCard: json['showBmiCard'] as bool?,
        reminderSkipsLoggedDays: json['reminderSkipsLoggedDays'] as bool?,
        userNutrientGoals: (json['userNutrientGoals'] as Map<String, dynamic>?)
            ?.map((k, e) => MapEntry(k, (e as num).toDouble())),
        shareRecentFoods: json['shareRecentFoods'] as bool?,
        compactLayout: json['compactLayout'] as bool?,
        customTrackersEnabled: json['customTrackersEnabled'] as bool?,
        autoExportFolder: json['autoExportFolder'] as String?,
        autoExportState: (json['autoExportState'] as Map<String, dynamic>?)
            ?.map((k, e) => MapEntry(k, e as String)),
        autoExportServer: json['autoExportServer'] as String?,
        autoExportServerState:
            (json['autoExportServerState'] as Map<String, dynamic>?)?.map(
              (k, e) => MapEntry(k, e as String),
            ),
        showEnergyAndMacros: json['showEnergyAndMacros'] as bool?,
        dailyTotalsEnabled: json['dailyTotalsEnabled'] as bool?,
        dailyTotalsState: (json['dailyTotalsState'] as Map<String, dynamic>?)
            ?.map((k, e) => MapEntry(k, e as String)),
        healthExportEnabled: json['healthExportEnabled'] as bool?,
        healthLastExportAt: json['healthLastExportAt'] == null
            ? null
            : DateTime.parse(json['healthLastExportAt'] as String),
        healthExportedDays:
            (json['healthExportedDays'] as Map<String, dynamic>?)?.map(
              (k, e) => MapEntry(k, e as String),
            ),
        energyUnitIndex: (json['energyUnitIndex'] as num?)?.toInt(),
      )
      ..userCarbGoalPct = (json['userCarbGoalPct'] as num?)?.toDouble()
      ..userProteinGoalPct = (json['userProteinGoalPct'] as num?)?.toDouble()
      ..userFatGoalPct = (json['userFatGoalPct'] as num?)?.toDouble();

Map<String, dynamic> _$ConfigDBOToJson(ConfigDBO instance) => <String, dynamic>{
  'hasAcceptedDisclaimer': instance.hasAcceptedDisclaimer,
  'hasAcceptedPolicy': instance.hasAcceptedPolicy,
  'hasAcceptedSendAnonymousData': instance.hasAcceptedSendAnonymousData,
  'selectedAppTheme': _$AppThemeDBOEnumMap[instance.selectedAppTheme]!,
  'usesImperialUnits': instance.usesImperialUnits,
  'userKcalAdjustment': instance.userKcalAdjustment,
  'userCarbGoalPct': instance.userCarbGoalPct,
  'userProteinGoalPct': instance.userProteinGoalPct,
  'userFatGoalPct': instance.userFatGoalPct,
  'showActivityTracking': instance.showActivityTracking,
  'notificationsEnabled': instance.notificationsEnabled,
  'notificationHour': instance.notificationHour,
  'notificationMinute': instance.notificationMinute,
  'selectedLocale': instance.selectedLocale,
  'showMealMacros': instance.showMealMacros,
  'showMicronutrients': instance.showMicronutrients,
  'usesKilojoules': instance.usesKilojoules,
  'mealKcalSharesPct': instance.mealKcalSharesPct,
  'customMealFormMode': instance.customMealFormMode,
  'dayStartOffsetHours': instance.dayStartOffsetHours,
  'nutrientPanelVisibility': instance.nutrientPanelVisibility,
  'diarySortPreferences': instance.diarySortPreferences,
  'dayStartOffsetMinutes': instance.dayStartOffsetMinutes,
  'dailyWaterGoalMl': instance.dailyWaterGoalMl,
  'fastingWarningAcknowledged': instance.fastingWarningAcknowledged,
  'useMaterialYou': instance.useMaterialYou,
  'accentColor': instance.accentColor,
  'scannerPortraitLock': instance.scannerPortraitLock,
  'usesImperialFoodUnits': instance.usesImperialFoodUnits,
  'usesImperialHeightUnits': instance.usesImperialHeightUnits,
  'bodyWeightUnitIndex': instance.bodyWeightUnitIndex,
  'foodSourceToggles': instance.foodSourceToggles,
  'isDemoData': instance.isDemoData,
  'healthImportEnabled': instance.healthImportEnabled,
  'healthWorkoutKcalMultiplier': instance.healthWorkoutKcalMultiplier,
  'healthLastImportAt': instance.healthLastImportAt?.toIso8601String(),
  'healthDeletedExternalIds': instance.healthDeletedExternalIds,
  'healthDeletedWorkouts': instance.healthDeletedWorkouts?.map(
    (k, e) => MapEntry(k, e.toIso8601String()),
  ),
  'policyNoticeRevisionSeen': instance.policyNoticeRevisionSeen,
  'defaultToRawFoodUnits': instance.defaultToRawFoodUnits,
  'trackedDaysOffsetMinutes': instance.trackedDaysOffsetMinutes,
  'localeSyncSeeded': instance.localeSyncSeeded,
  'hasLeftTip': instance.hasLeftTip,
  'extraMeals': instance.extraMeals,
  'energyEquation': instance.energyEquation,
  'showMealKcalTargets': instance.showMealKcalTargets,
  'shareRecentFoods': instance.shareRecentFoods,
  'trendsChartOrder': instance.trendsChartOrder,
  'userFixedKcalGoal': instance.userFixedKcalGoal,
  'compactLayout': instance.compactLayout,
  'userMacroGoalsInGrams': instance.userMacroGoalsInGrams,
  'userCarbGoalGrams': instance.userCarbGoalGrams,
  'userProteinGoalGrams': instance.userProteinGoalGrams,
  'userFatGoalGrams': instance.userFatGoalGrams,
  'weekdayKcalTargets': instance.weekdayKcalTargets?.map(
    (k, e) => MapEntry(k.toString(), e),
  ),
  'autoExportFolder': instance.autoExportFolder,
  'autoExportState': instance.autoExportState,
  'autoExportServer': instance.autoExportServer,
  'autoExportServerState': instance.autoExportServerState,
  'showEnergyAndMacros': instance.showEnergyAndMacros,
  'dailyTotalsEnabled': instance.dailyTotalsEnabled,
  'dailyTotalsState': instance.dailyTotalsState,
  'showBmiCard': instance.showBmiCard,
  'reminderSkipsLoggedDays': instance.reminderSkipsLoggedDays,
  'userNutrientGoals': instance.userNutrientGoals,
  'customTrackersEnabled': instance.customTrackersEnabled,
  'healthExportEnabled': instance.healthExportEnabled,
  'healthLastExportAt': instance.healthLastExportAt?.toIso8601String(),
  'healthExportedDays': instance.healthExportedDays,
  'energyUnitIndex': instance.energyUnitIndex,
};

const _$AppThemeDBOEnumMap = {
  AppThemeDBO.light: 'light',
  AppThemeDBO.dark: 'dark',
  AppThemeDBO.system: 'system',
};
