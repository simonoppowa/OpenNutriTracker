import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/data_source/profile_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/body_fat_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_event_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/waist_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/hip_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_service.dart';

import '../../../helpers/fake_hive_db_provider.dart';
import 'fake_auto_export_folder.dart';

ProfileEntity testProfile(String id) =>
    ProfileEntity(id: id, name: id, createdAt: DateTime(2026), boxSuffix: id);

/// Real boxes in memory, with a config and a weight log per profile.
class AutoExportTestDb extends FakeHiveDBProvider {
  final configs = <String, Box<ConfigDBO>>{};
  final weights = <String, Box<WeightLogDBO>>{};

  AutoExportTestDb._({
    required super.appConfigBox,
    required super.intakeBox,
    required super.userActivityBox,
    required super.userBox,
    required super.trackedDayBox,
    required super.favouriteMealBox,
    required super.recipeBox,
    required super.customMealBox,
    required super.cachedOffMealBox,
    required super.customActivityTemplateBox,
    required super.profileBox,
    required super.waistLogBox,
    required super.hipLogBox,
    required super.bodyFatLogBox,
    required super.customTrackerBox,
    required super.customTrackerEventBox,
  }) : super(activeProfileId: 'a');

  static Future<AutoExportTestDb> open({bool secondProfile = false}) async {
    Future<Box<T>> box<T>(String name) =>
        Hive.openBox<T>(name, bytes: Uint8List(0));
    final db = AutoExportTestDb._(
      appConfigBox: await box<ConfigDBO>('app'),
      intakeBox: await box<IntakeDBO>('intake'),
      userActivityBox: await box<UserActivityDBO>('activity'),
      userBox: await box<UserDBO>('user'),
      trackedDayBox: await box<TrackedDayDBO>('day'),
      favouriteMealBox: await box<FavouriteMealDBO>('favourite'),
      recipeBox: await box<RecipeDBO>('recipe'),
      customMealBox: await box<MealDBO>('meal'),
      cachedOffMealBox: await box<MealDBO>('cached'),
      customActivityTemplateBox: await box<CustomActivityTemplateDBO>('tmpl'),
      profileBox: await box<ProfileDBO>('profile'),
      waistLogBox: await box<WaistLogDBO>('waist'),
      hipLogBox: await box<HipLogDBO>('hip'),
      bodyFatLogBox: await box<BodyFatLogDBO>('body_fat'),
      customTrackerBox: await box<CustomTrackerDBO>('tracker'),
      customTrackerEventBox: await box<CustomTrackerEventDBO>('event'),
    );
    for (final id in ['a', if (secondProfile) 'b']) {
      final name = HiveDBProvider.boxNameFor(HiveDBProvider.configBoxName, id);
      db.configs[id] = await box<ConfigDBO>(name);
      db.weights[id] = await box<WeightLogDBO>('weight_$id');
      await db.profileBox.put(
        id,
        ProfileDBO.fromProfileEntity(testProfile(id)),
      );
      db.activeProfileId = id;
      await ConfigDataSource(db).initializeConfig();
    }
    db.activeProfileId = 'a';
    return db;
  }

  @override
  Box<ConfigDBO> get configBox => configs[activeProfileId]!;

  @override
  Box<WeightLogDBO> get weightLogBox => weights[activeProfileId]!;

  @override
  Future<void> switchProfile(String profileId, String boxSuffix) async {
    activeProfileId = profileId;
    notifyListeners();
  }

  @override
  Future<Box<E>> openScopedBox<E>(String baseName, String boxSuffix) =>
      Hive.openBox<E>(
        HiveDBProvider.boxNameFor(baseName, boxSuffix),
        bytes: Uint8List(0),
      );

  /// The profiles whose boxes were dropped.
  final deleted = <String>[];

  @override
  Future<void> deleteProfileBoxes(String boxSuffix) async =>
      deleted.add(boxSuffix);

  Future<void> logWeight(double kg) => weightLogBox.put(
    '$kg',
    WeightLogDBO(date: DateTime(2026, 1, 1), weightKg: kg),
  );
}

class _HookedConfig extends ConfigDataSource {
  final AutoExportHarness _harness;

  _HookedConfig(super.db, this._harness);

  @override
  Future<void> setAutoExport(String? folder, Map<String, String>? state) async {
    await super.setAutoExport(folder, state);
    await _harness.onStateStored?.call();
  }
}

class AutoExportHarness {
  final AutoExportTestDb db;
  final FakeAutoExportFolder folder;

  /// How often the diary was read for an export.
  int assembled = 0;

  /// Runs while the service stores its state.
  Future<void> Function()? onStateStored;

  /// Thrown instead of building the export.
  Object? assembleError;

  late AutoExportService service = newService();

  AutoExportHarness(this.db, this.folder);

  /// A second one stands for the app after a restart.
  AutoExportService newService({
    Duration quietPeriod = const Duration(hours: 1),
  }) => AutoExportService(
    db,
    _HookedConfig(db, this),
    ProfileRepository(ProfileDataSource(db)),
    folder,
    () async {
      assembled++;
      if (assembleError case final error?) throw error;
      final content = utf8.encode(
        jsonEncode({
          'profile': db.activeProfileId,
          'weights': db.weightLogBox.values.map((w) => w.weightKg).toList(),
        }),
      );
      return Archive()
        ..addFile(ArchiveFile('weight_log.json', content.length, content));
    },
    quietPeriod: quietPeriod,
  );

  /// What the one export file in [name] holds; null without a file.
  Map<String, dynamic>? exported(String name) {
    final files = folder.folders[name]!;
    if (files.isEmpty) return null;
    final archive = ZipDecoder().decodeBytes(files.values.single);
    return jsonDecode(utf8.decode(archive.files.single.readBytes()!))
        as Map<String, dynamic>;
  }
}
