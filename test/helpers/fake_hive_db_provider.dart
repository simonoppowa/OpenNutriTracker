import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/body_fat_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_event_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/fasting_session_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/kept_barcode_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/prepared_food_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/waist_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/hip_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// Test double for [HiveDBProvider]. Data sources now resolve their box
/// through the provider, so unit tests inject the box(es) they need here.
/// Accessing a box that wasn't provided throws, which keeps tests honest
/// about what they actually touch. The user box is the one exception: without
/// one, looking up the profile finds none, see [_NoUserBox].
class FakeHiveDBProvider extends HiveDBProvider {
  final Box<ConfigDBO>? _configBox;
  final Box<ConfigDBO>? _appConfigBox;
  final Box<IntakeDBO>? _intakeBox;
  final Box<UserActivityDBO>? _userActivityBox;
  final Box<UserDBO>? _userBox;
  final Box<TrackedDayDBO>? _trackedDayBox;
  final Box<MealDBO>? _customMealBox;
  final Box<MealDBO>? _cachedOffMealBox;
  final Box<RecipeDBO>? _recipeBox;
  final Box<CustomActivityTemplateDBO>? _customActivityTemplateBox;
  final Box<WeightLogDBO>? _weightLogBox;
  final Box<WaistLogDBO>? _waistLogBox;
  final Box<HipLogDBO>? _hipLogBox;
  final Box<BodyFatLogDBO>? _bodyFatLogBox;
  final Box<WaterIntakeDBO>? _waterIntakeBox;
  final Box<FastingSessionDBO>? _fastingBox;
  final Box<FavouriteMealDBO>? _favouriteMealBox;
  final Box<DateTime>? _hiddenRecentBox;
  final Box<PreparedFoodDBO>? _preparedFoodBox;
  final Box<KeptBarcodeDBO>? _keptBarcodeBox;
  final Box<CustomTrackerDBO>? _customTrackerBox;
  final Box<CustomTrackerEventDBO>? _customTrackerEventBox;
  final Box<ProfileDBO>? _profileBox;

  /// The profile the injected boxes belong to.
  ///
  /// Mutable so a test can simulate a profile switch landing in the middle of
  /// an operation (#944) — the real provider swaps its whole box-set at that
  /// moment, but for a guard that only compares identities, moving this is
  /// the switch.
  @override
  String activeProfileId;

  FakeHiveDBProvider({
    this.activeProfileId = 'test-profile',
    Box<ConfigDBO>? configBox,
    Box<ConfigDBO>? appConfigBox,
    Box<IntakeDBO>? intakeBox,
    Box<UserActivityDBO>? userActivityBox,
    Box<UserDBO>? userBox,
    Box<TrackedDayDBO>? trackedDayBox,
    Box<MealDBO>? customMealBox,
    Box<MealDBO>? cachedOffMealBox,
    Box<RecipeDBO>? recipeBox,
    Box<CustomActivityTemplateDBO>? customActivityTemplateBox,
    Box<WeightLogDBO>? weightLogBox,
    Box<WaistLogDBO>? waistLogBox,
    Box<HipLogDBO>? hipLogBox,
    Box<BodyFatLogDBO>? bodyFatLogBox,
    Box<WaterIntakeDBO>? waterIntakeBox,
    Box<FastingSessionDBO>? fastingBox,
    Box<FavouriteMealDBO>? favouriteMealBox,
    Box<DateTime>? hiddenRecentBox,
    Box<PreparedFoodDBO>? preparedFoodBox,
    Box<KeptBarcodeDBO>? keptBarcodeBox,
    Box<CustomTrackerDBO>? customTrackerBox,
    Box<CustomTrackerEventDBO>? customTrackerEventBox,
    Box<ProfileDBO>? profileBox,
  })  : _configBox = configBox,
        _appConfigBox = appConfigBox ?? configBox,
        _intakeBox = intakeBox,
        _userActivityBox = userActivityBox,
        _userBox = userBox,
        _trackedDayBox = trackedDayBox,
        _customMealBox = customMealBox,
        _cachedOffMealBox = cachedOffMealBox,
        _recipeBox = recipeBox,
        _customActivityTemplateBox = customActivityTemplateBox,
        _weightLogBox = weightLogBox,
        _waistLogBox = waistLogBox,
        _hipLogBox = hipLogBox,
        _bodyFatLogBox = bodyFatLogBox,
        _waterIntakeBox = waterIntakeBox,
        _fastingBox = fastingBox,
        _favouriteMealBox = favouriteMealBox,
        _hiddenRecentBox = hiddenRecentBox,
        _preparedFoodBox = preparedFoodBox,
        _keptBarcodeBox = keptBarcodeBox,
        _customTrackerBox = customTrackerBox,
        _customTrackerEventBox = customTrackerEventBox,
        _profileBox = profileBox;

  T _require<T>(T? box) {
    if (box == null) {
      throw StateError('FakeHiveDBProvider: box not provided for this test');
    }
    return box;
  }

  @override
  Box<ConfigDBO> get configBox => _require(_configBox);
  @override
  Box<ConfigDBO> get appConfigBox => _require(_appConfigBox);
  @override
  Box<IntakeDBO> get intakeBox => _require(_intakeBox);
  @override
  Box<UserActivityDBO> get userActivityBox => _require(_userActivityBox);
  @override
  Box<UserDBO> get userBox => _userBox ?? _NoUserBox();
  @override
  Box<TrackedDayDBO> get trackedDayBox => _require(_trackedDayBox);
  @override
  Box<MealDBO> get customMealBox => _require(_customMealBox);
  @override
  Box<MealDBO> get cachedOffMealBox => _require(_cachedOffMealBox);
  @override
  Box<RecipeDBO> get recipeBox => _require(_recipeBox);
  @override
  Box<CustomActivityTemplateDBO> get customActivityTemplateBox =>
      _require(_customActivityTemplateBox);
  @override
  Box<WeightLogDBO> get weightLogBox => _require(_weightLogBox);
  @override
  Box<WaistLogDBO> get waistLogBox => _require(_waistLogBox);
  @override
  Box<HipLogDBO> get hipLogBox => _require(_hipLogBox);
  @override
  Box<BodyFatLogDBO> get bodyFatLogBox => _require(_bodyFatLogBox);
  @override
  Box<WaterIntakeDBO> get waterIntakeBox => _require(_waterIntakeBox);
  @override
  Box<FastingSessionDBO> get fastingBox => _require(_fastingBox);
  @override
  Box<FavouriteMealDBO> get favouriteMealBox => _require(_favouriteMealBox);
  @override
  Box<DateTime> get hiddenRecentBox => _require(_hiddenRecentBox);
  @override
  Box<PreparedFoodDBO> get preparedFoodBox => _require(_preparedFoodBox);

  @override
  Box<KeptBarcodeDBO> get keptBarcodeBox => _require(_keptBarcodeBox);
  @override
  Box<CustomTrackerDBO> get customTrackerBox => _require(_customTrackerBox);
  @override
  Box<CustomTrackerEventDBO> get customTrackerEventBox =>
      _require(_customTrackerEventBox);
  @override
  Box<ProfileDBO> get profileBox => _require(_profileBox);
}

/// Stands in when a test gives no user box. Writing a tracked day looks up
/// the profile's weight goal (#548), so a test about tracked days alone reads
/// "no profile saved". Any other use of the box still throws.
class _NoUserBox extends Fake implements Box<UserDBO> {
  @override
  UserDBO? get(dynamic key, {UserDBO? defaultValue}) => defaultValue;
}
