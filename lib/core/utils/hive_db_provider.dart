import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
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
import 'package:opennutritracker/core/utils/hive_box_recovery.dart';
import 'package:opennutritracker/core/utils/hive_storage_integrity_exception.dart';
import 'package:opennutritracker/hive_registrar.g.dart';
import 'package:path_provider/path_provider.dart';
import 'package:synchronized/synchronized.dart';

/// Owns every Hive box the app uses.
///
/// Boxes fall into two groups. The **global** ones are shared across every
/// profile: the Open Food Facts response cache, the profile registry, the
/// app-wide settings (theme, language, units, notifications, ...), and the
/// reusable content libraries (custom meals, recipes, activity templates).
/// The **per-profile** ones are each profile's own private data — the meal,
/// activity, weight, body fat, waist, hip, water and fasting logs,
/// tracked-day totals, the user's body stats, their favourites, the barcodes
/// they kept to look up later, their custom trackers, and the personal
/// nutrition goals in ConfigBox.
///
/// Per-profile boxes are named by appending the active profile's
/// `boxSuffix`. The first profile carries an empty suffix, so it resolves
/// to the original box names already on disk; that is what lets an
/// existing user keep all their data untouched when they upgrade into a
/// multi-profile build. Switching profiles closes the current set and
/// opens the target's, so the per-profile getters always hand back the
/// boxes belonging to whoever is active right now.
class HiveDBProvider extends ChangeNotifier {
  static bool _adaptersRegistered = false;

  static const configBoxName = 'ConfigBox';
  static const intakeBoxName = 'IntakeBox';
  static const userActivityBoxName = 'UserActivityBox';
  static const userBoxName = 'UserBox';
  static const trackedDayBoxName = 'TrackedDayBox';
  static const customMealBoxName = 'CustomMealBox';
  static const recipeBoxName = 'RecipeBox';
  static const cachedOffMealBoxName = 'CachedOffMealBox';
  // Sidecar to cachedOffMealBox: maps meal `code` -> millisSinceEpoch of
  // last "touch" (creation or user re-select). Used by the TTL sweep so
  // unused cache entries age out after 90 days.
  static const cachedOffMealTimestampsBoxName = 'CachedOffMealTimestampsBox';
  // #70 follow-up: saved Custom activity templates (name + typical kcal).
  static const customActivityTemplateBoxName = 'CustomActivityTemplateBox';
  static const weightLogBoxName = 'WeightLogBox';
  // #1629: waist measurements, one per day.
  static const waistLogBoxName = 'WaistLogBox';
  // #1629: hip measurements, one per day.
  static const hipLogBoxName = 'HipLogBox';
  // #1287: body fat readings, one per day.
  static const bodyFatLogBoxName = 'BodyFatLogBox';
  // #32: per-entry water intake log keyed by uuid; one row per sip so the
  // dialog's "undo last" can roll a single entry back without losing the
  // rest of the day.
  static const waterIntakeBoxName = 'WaterIntakeBox';
  // #84: persisted fasting sessions, one record per start. The data layer
  // intentionally keeps cancelled and completed sessions side by side with no
  // success/failure label on the record — see `FastingSessionDBO`.
  static const fastingBoxName = 'FastingBox';
  // #1307: the foods and meals the user starred. Per-profile — it is the
  // list of what *this* person usually eats, unlike the shared custom-meal
  // and recipe libraries it may point into.
  static const favouriteMealBoxName = 'FavouriteMealBox';
  // #1198: the diary entries whose foods the user removed from the add-meal
  // Recently list, keyed by entry id. Per-profile, like the entries.
  static const hiddenRecentBoxName = 'HiddenRecentBox';
  // #745: food cooked ahead. Per-profile, because the portions left follow
  // from the profile's own diary entries.
  static const preparedFoodBoxName = 'PreparedFoodBox';

  // #1692: barcodes scanned without a connection, kept to look up later.
  // Per-profile, because each row is a diary entry in waiting.
  static const keptBarcodeBoxName = 'KeptBarcodeBox';

  // #1304: what the user counts under names of their own, and each time they
  // did. Two boxes, so logging does not rewrite the tracker.
  static const customTrackerBoxName = 'CustomTrackerBox';
  static const customTrackerEventBoxName = 'CustomTrackerEventBox';
  // #471: registry of profiles. Global — shared across every profile so
  // the app can enumerate and switch profiles before any one of them is
  // active.
  static const profileBoxName = 'ProfileBox';
  // #471: app-wide settings shared across every profile (theme, language,
  // units, notifications, anonymous-data consent, view preferences, ...).
  // Only the genuinely personal nutrition goals live in the per-profile
  // ConfigBox; everything else is read from here.
  static const appConfigBoxName = 'AppConfigBox';

  // The base names of every per-profile box, used when opening, closing,
  // or deleting a profile's box-set. The custom-meal, recipe and
  // activity-template libraries are deliberately NOT here — they are shared
  // content (see the global boxes below), not per-profile data.
  static const perProfileBoxNames = <String>[
    configBoxName,
    intakeBoxName,
    userActivityBoxName,
    userBoxName,
    trackedDayBoxName,
    weightLogBoxName,
    waistLogBoxName,
    hipLogBoxName,
    bodyFatLogBoxName,
    waterIntakeBoxName,
    fastingBoxName,
    favouriteMealBoxName,
    hiddenRecentBoxName,
    preparedFoodBoxName,
    keptBarcodeBoxName,
    customTrackerBoxName,
    customTrackerEventBoxName,
  ];

  // The only boxes that hold nothing the user entered: what a search or a scan
  // downloaded, and when. A diary entry, recipe or favourite keeps its own copy
  // of the food. So these, and no other box, may be emptied when nothing in
  // them can be read (#1628).
  static const downloadedBoxNames = <String>[
    cachedOffMealBoxName,
    cachedOffMealTimestampsBoxName,
  ];

  // Global boxes — opened once, never closed on a profile switch.
  late final Box<MealDBO> cachedOffMealBox;
  late final Box<int> cachedOffMealTimestampsBox;
  late final Box<ProfileDBO> profileBox;
  // Backed by a getter so a scoped provider (cross-profile writes) can point
  // it at the real shared box without going through initHiveDB.
  late final Box<ConfigDBO> _appConfigBox;
  Box<ConfigDBO> get appConfigBox => _appConfigBox;
  // Shared content libraries — reusable definitions, not personal logs, so
  // every profile draws from the same set.
  late final Box<MealDBO> customMealBox;
  late final Box<RecipeDBO> recipeBox;
  late final Box<CustomActivityTemplateDBO> customActivityTemplateBox;

  // Per-profile boxes. Nullable rather than `late` so that a read during
  // the brief close/open window of a profile switch throws a descriptive
  // error through `_requireBox` instead of Hive's opaque closed-box error.
  Box<ConfigDBO>? _configBox;
  Box<IntakeDBO>? _intakeBox;
  Box<UserActivityDBO>? _userActivityBox;
  Box<UserDBO>? _userBox;
  Box<TrackedDayDBO>? _trackedDayBox;
  Box<WeightLogDBO>? _weightLogBox;
  Box<WaistLogDBO>? _waistLogBox;
  Box<HipLogDBO>? _hipLogBox;
  Box<BodyFatLogDBO>? _bodyFatLogBox;
  Box<WaterIntakeDBO>? _waterIntakeBox;
  Box<FastingSessionDBO>? _fastingBox;
  Box<FavouriteMealDBO>? _favouriteMealBox;
  Box<DateTime>? _hiddenRecentBox;
  Box<PreparedFoodDBO>? _preparedFoodBox;
  Box<KeptBarcodeDBO>? _keptBarcodeBox;
  Box<CustomTrackerDBO>? _customTrackerBox;
  Box<CustomTrackerEventDBO>? _customTrackerEventBox;

  late final HiveAesCipher _cipher;
  String _activeProfileId = '';
  String _activeBoxSuffix = '';
  bool _switching = false;

  /// How many callers are using each box opened for a profile other than the
  /// active one. Hive hands every opener the same box, so it may close only
  /// when the last of them is done with it.
  final _scopedBoxUsers = <String, int>{};

  /// Held while per-profile boxes open or close. Hive still hands out a box
  /// that has begun to close, so a profile switched to or copied into just
  /// then would be left with a dead one.
  final _boxSetLock = Lock();
  int _otherProfilesRevision = 0;

  String get activeProfileId => _activeProfileId;

  /// Changes whenever another profile's boxes may have changed: a profile
  /// switch, a profile's deletion, or a box opened to be written. What was
  /// read from those boxes stays true for as long as this does (#1250).
  int get otherProfilesRevision => _otherProfilesRevision;

  /// Names the active profile's box-set, see [boxNameFor].
  String get activeBoxSuffix => _activeBoxSuffix;

  Box<ConfigDBO> get configBox => _requireBox(_configBox, configBoxName);
  Box<IntakeDBO> get intakeBox => _requireBox(_intakeBox, intakeBoxName);
  Box<UserActivityDBO> get userActivityBox =>
      _requireBox(_userActivityBox, userActivityBoxName);
  Box<UserDBO> get userBox => _requireBox(_userBox, userBoxName);
  Box<TrackedDayDBO> get trackedDayBox =>
      _requireBox(_trackedDayBox, trackedDayBoxName);
  Box<WeightLogDBO> get weightLogBox =>
      _requireBox(_weightLogBox, weightLogBoxName);
  Box<WaistLogDBO> get waistLogBox =>
      _requireBox(_waistLogBox, waistLogBoxName);
  Box<HipLogDBO> get hipLogBox => _requireBox(_hipLogBox, hipLogBoxName);
  Box<BodyFatLogDBO> get bodyFatLogBox =>
      _requireBox(_bodyFatLogBox, bodyFatLogBoxName);
  Box<WaterIntakeDBO> get waterIntakeBox =>
      _requireBox(_waterIntakeBox, waterIntakeBoxName);
  Box<FastingSessionDBO> get fastingBox =>
      _requireBox(_fastingBox, fastingBoxName);
  Box<FavouriteMealDBO> get favouriteMealBox =>
      _requireBox(_favouriteMealBox, favouriteMealBoxName);
  Box<DateTime> get hiddenRecentBox =>
      _requireBox(_hiddenRecentBox, hiddenRecentBoxName);
  Box<PreparedFoodDBO> get preparedFoodBox =>
      _requireBox(_preparedFoodBox, preparedFoodBoxName);

  Box<KeptBarcodeDBO> get keptBarcodeBox =>
      _requireBox(_keptBarcodeBox, keptBarcodeBoxName);

  Box<CustomTrackerDBO> get customTrackerBox =>
      _requireBox(_customTrackerBox, customTrackerBoxName);
  Box<CustomTrackerEventDBO> get customTrackerEventBox =>
      _requireBox(_customTrackerEventBox, customTrackerEventBoxName);

  Box<T> _requireBox<T>(Box<T>? box, String name) {
    if (_switching) {
      throw StateError(
        'Tried to read "$name" while a profile switch was in progress.',
      );
    }
    if (box == null) {
      throw StateError(
        'Tried to read "$name" before any profile box-set was opened.',
      );
    }
    return box;
  }

  /// Resolves a per-profile box name for a given profile suffix. The
  /// default profile (`suffix == ''`) keeps the legacy unsuffixed name.
  static String boxNameFor(String base, String suffix) =>
      suffix.isEmpty ? base : '${base}_$suffix';

  /// Opens the global boxes and registers all adapters. Per-profile
  /// boxes are opened separately via [openProfileBoxes] once the caller
  /// (the locator's startup migration) has decided which profile is
  /// active.
  Future<void> initHiveDB(Uint8List encryptionKey) async {
    _cipher = HiveAesCipher(encryptionKey);
    await Hive.initFlutter();
    // Delegate to the generated registrar so any new DBO type added to
    // the project is registered automatically on the next `just build`.
    // Registering by hand had drifted out of sync — `CaloriesProfileDBO`
    // (#7 on UserDBO) was missing, causing every save with a non-null
    // hormone profile to throw, which the previous broken async chains
    // swallowed silently. Result: profile reset to null on app relaunch.
    _registerAdapters();

    await _checkNoOtherProcessHoldsABox();
    profileBox = await _openEncryptedBox(profileBoxName);
    cachedOffMealBox = await _openEncryptedBox(cachedOffMealBoxName);
    cachedOffMealTimestampsBox = await _openEncryptedBox(
      cachedOffMealTimestampsBoxName,
    );
    _appConfigBox = await _openEncryptedBox(appConfigBoxName);
    customMealBox = await _openEncryptedBox(customMealBoxName);
    recipeBox = await _openEncryptedBox(recipeBoxName);
    customActivityTemplateBox = await _openEncryptedBox(
      customActivityTemplateBoxName,
    );
  }

  /// Throws the [FileSystemException] of the refused lock when another process
  /// has a box open. Hive refuses such a box too, but deletes its lock file
  /// while doing so, and then opens it on the next try, next to the other
  /// process: both would write to the same file.
  Future<void> _checkNoOtherProcessHoldsABox() async {
    final directory = await getApplicationDocumentsDirectory();
    if (!await directory.exists()) return;
    await for (final file in directory.list(followLinks: false)) {
      if (file is! File || !file.path.endsWith('.lock')) continue;
      final name = file.uri.pathSegments.last.replaceFirst('.lock', '');
      // Closing any handle on the file would give up this process's own lock.
      if (Hive.isBoxOpen(name)) continue;
      // Appending does not empty the file, which is the other process's.
      final handle = await file.open(mode: FileMode.append);
      try {
        await handle.lock();
      } finally {
        await handle.close();
      }
    }
  }

  /// Opens the per-profile box-set for [profileId] / [boxSuffix] and
  /// marks it active. Used at startup for the active profile.
  ///
  /// When a box cannot be opened, no profile is active afterwards and
  /// [activeProfileId] is empty: every per-profile getter throws rather than
  /// handing out the boxes that did open.
  Future<void> openProfileBoxes(String profileId, String boxSuffix) async {
    _activeProfileId = profileId;
    _activeBoxSuffix = boxSuffix;
    try {
      await _openActiveProfileBoxes();
    } catch (_) {
      _activeProfileId = '';
      try {
        await _closeActiveProfileBoxes();
      } catch (_) {
        // What kept the profile from opening is the error to report.
      }
      rethrow;
    }
  }

  /// Closes the current profile's box-set and opens [profileId]'s. The
  /// `_switching` guard makes any racing read fail loudly rather than
  /// hitting a half-open box. A second call while the first is still
  /// in-flight is silently ignored to avoid interleaving close/open
  /// cycles.
  ///
  /// A failure leaves no profile active, as in [openProfileBoxes]. Going back
  /// to the previous one is up to the caller, `SwitchProfileUsecase`.
  Future<void> switchProfile(String profileId, String boxSuffix) async {
    if (profileId == _activeProfileId) return;
    if (_switching) return;
    _switching = true;
    _otherProfilesRevision++;
    try {
      await _boxSetLock.synchronized(() async {
        await _closeActiveProfileBoxes();
        await openProfileBoxes(profileId, boxSuffix);
      });
    } catch (_) {
      _activeProfileId = '';
      rethrow;
    } finally {
      _switching = false;
    }
    notifyListeners();
  }

  Future<void> _openActiveProfileBoxes() async {
    final suffix = _activeBoxSuffix;
    _configBox = await _openEncryptedBox(boxNameFor(configBoxName, suffix));
    _intakeBox = await _openEncryptedBox(boxNameFor(intakeBoxName, suffix));
    _userActivityBox = await _openEncryptedBox(
      boxNameFor(userActivityBoxName, suffix),
    );
    _userBox = await _openEncryptedBox(boxNameFor(userBoxName, suffix));
    _trackedDayBox = await _openEncryptedBox(
      boxNameFor(trackedDayBoxName, suffix),
    );
    _weightLogBox = await _openEncryptedBox(
      boxNameFor(weightLogBoxName, suffix),
    );
    _waistLogBox = await _openEncryptedBox(boxNameFor(waistLogBoxName, suffix));
    _hipLogBox = await _openEncryptedBox(boxNameFor(hipLogBoxName, suffix));
    _bodyFatLogBox = await _openEncryptedBox(
      boxNameFor(bodyFatLogBoxName, suffix),
    );
    _waterIntakeBox = await _openEncryptedBox(
      boxNameFor(waterIntakeBoxName, suffix),
    );
    _fastingBox = await _openEncryptedBox(boxNameFor(fastingBoxName, suffix));
    _favouriteMealBox = await _openEncryptedBox(
      boxNameFor(favouriteMealBoxName, suffix),
    );
    _hiddenRecentBox = await _openEncryptedBox(
      boxNameFor(hiddenRecentBoxName, suffix),
    );
    _preparedFoodBox = await _openEncryptedBox(
      boxNameFor(preparedFoodBoxName, suffix),
    );
    _keptBarcodeBox = await _openEncryptedBox(
      boxNameFor(keptBarcodeBoxName, suffix),
    );
    _customTrackerBox = await _openEncryptedBox(
      boxNameFor(customTrackerBoxName, suffix),
    );
    _customTrackerEventBox = await _openEncryptedBox(
      boxNameFor(customTrackerEventBoxName, suffix),
    );
  }

  Future<void> _closeActiveProfileBoxes() async {
    await Future.wait([
      if (_configBox != null) _configBox!.close(),
      if (_intakeBox != null) _intakeBox!.close(),
      if (_userActivityBox != null) _userActivityBox!.close(),
      if (_userBox != null) _userBox!.close(),
      if (_trackedDayBox != null) _trackedDayBox!.close(),
      if (_weightLogBox != null) _weightLogBox!.close(),
      if (_waistLogBox != null) _waistLogBox!.close(),
      if (_hipLogBox != null) _hipLogBox!.close(),
      if (_bodyFatLogBox != null) _bodyFatLogBox!.close(),
      if (_waterIntakeBox != null) _waterIntakeBox!.close(),
      if (_fastingBox != null) _fastingBox!.close(),
      if (_favouriteMealBox != null) _favouriteMealBox!.close(),
      if (_hiddenRecentBox != null) _hiddenRecentBox!.close(),
      if (_preparedFoodBox != null) _preparedFoodBox!.close(),
      if (_keptBarcodeBox != null) _keptBarcodeBox!.close(),
      if (_customTrackerBox != null) _customTrackerBox!.close(),
      if (_customTrackerEventBox != null) _customTrackerEventBox!.close(),
    ]);
    _configBox = null;
    _intakeBox = null;
    _userActivityBox = null;
    _userBox = null;
    _trackedDayBox = null;
    _weightLogBox = null;
    _waistLogBox = null;
    _hipLogBox = null;
    _bodyFatLogBox = null;
    _waterIntakeBox = null;
    _fastingBox = null;
    _favouriteMealBox = null;
    _hiddenRecentBox = null;
    _preparedFoodBox = null;
    _keptBarcodeBox = null;
    _customTrackerBox = null;
    _customTrackerEventBox = null;
  }

  Future<Box<E>> _openEncryptedBox<E>(String name) async {
    try {
      return await Hive.openBox<E>(
        name,
        encryptionCipher: _cipher,
        // Wrong encryption key makes frame CRCs fail. Hive's default
        // crashRecovery=true then truncates the file to "repair" it, which
        // silently wipes user data after a secure-storage key loss. Fail loud
        // instead so the data files remain intact for recovery.
        crashRecovery: false,
      );
    } on HiveError catch (error, stackTrace) {
      // Typical messages: "Wrong checksum in hive file. Box may be
      // corrupted." or "Could not read the box. The encryption cipher may be
      // wrong or the box may be corrupted."
      final lower = error.message.toLowerCase();
      if (lower.contains('checksum') ||
          lower.contains('corrupted') ||
          lower.contains('crc')) {
        Error.throwWithStackTrace(
          await _classifyDamagedBox(name, error),
          stackTrace,
        );
      }
      rethrow;
    }
  }

  /// Tells damage that can be repaired from a possible wrong key, which gets
  /// no repair offer. See [HiveBoxRecovery].
  Future<HiveStorageIntegrityException> _classifyDamagedBox(
    String name,
    HiveError error,
  ) async {
    try {
      // Hive.initFlutter() keeps the boxes in the documents directory.
      final directory = (await getApplicationDocumentsDirectory()).path;
      final recovery = HiveBoxRecovery(
        directory,
        _cipher,
        rebuildable: {for (final box in downloadedBoxNames) box.toLowerCase()},
      );
      final damaged = await recovery.findDamagedBoxes();
      final failed = damaged
          .where((box) => box.name == name.toLowerCase())
          .firstOrNull;
      if (failed != null) {
        return HiveStorageIntegrityException.boxDamaged(
          error,
          atEnd: failed.repair == HiveBoxRepair.cutEnd,
          damagedBoxes: damaged,
          recover: () => recovery.recoverDamagedBoxes(damaged),
        );
      }
    } catch (_) {
      // Unclassified stays on the safe side: no repair is offered.
    }
    return HiveStorageIntegrityException.wrongKeyOrCorrupted(error);
  }

  /// The folders that repairs of damaged boxes, in this run or an earlier
  /// one, put their copies in. Null when that cannot be told.
  static Future<List<String>?> repairBackupFolders() async {
    try {
      return await HiveBoxRecovery.backupFolders(
        (await getApplicationDocumentsDirectory()).path,
      );
    } catch (_) {
      return null;
    }
  }

  /// Opens (or returns the already-open) box for an arbitrary profile
  /// suffix, using the shared encryption cipher. Used to read/write a
  /// profile other than the active one — e.g. copying a meal into another
  /// profile — without disturbing the active box-set.
  Future<Box<E>> openScopedBox<E>(String baseName, String boxSuffix) {
    _otherProfilesRevision++;
    return _boxSetLock.synchronized(
      () => _acquireScopedBox<E>(boxNameFor(baseName, boxSuffix)),
    );
  }

  Future<Box<E>> _acquireScopedBox<E>(String name) async {
    final box = await _openEncryptedBox<E>(name);
    _scopedBoxUsers[name] = (_scopedBoxUsers[name] ?? 0) + 1;
    return box;
  }

  /// Closes a box previously opened via [openScopedBox]. Callers that open a
  /// scoped box-set for a one-off operation (e.g. copying an intake into a
  /// profile that isn't active) should close it afterwards so it doesn't
  /// stay resident — mirroring how switching profiles closes the outgoing
  /// box-set. A no-op if the box isn't open.
  ///
  /// The box stays open while another caller still uses it, or when its
  /// profile has become the active one in the meantime. Whoever writes to a
  /// profile's boxes still opens, uses and closes them inside
  /// `withTrackedDayLock`, so that two changes do not mix.
  Future<void> closeScopedBox<E>(String baseName, String boxSuffix) {
    _otherProfilesRevision++;
    return _releaseScopedBox<E>(baseName, boxSuffix);
  }

  Future<void> _releaseScopedBox<E>(String baseName, String boxSuffix) =>
      _boxSetLock.synchronized(() async {
        final name = boxNameFor(baseName, boxSuffix);
        final usersLeft = (_scopedBoxUsers.remove(name) ?? 1) - 1;
        if (usersLeft > 0) {
          _scopedBoxUsers[name] = usersLeft;
          return;
        }
        final belongsToActive =
            _activeProfileId.isNotEmpty && boxSuffix == _activeBoxSuffix;
        if (!belongsToActive && Hive.isBoxOpen(name)) {
          await Hive.box<E>(name).close();
        }
      });

  /// Runs [read] on a box of a profile that need not be active, and closes
  /// the box again. Returns null, and creates nothing on disk, when that
  /// profile has no such box. Throws when the box cannot be opened.
  ///
  /// [read] must not write; see [openScopedBox] for that.
  Future<R?> readScopedBox<E, R>(
    String baseName,
    String boxSuffix,
    R Function(Box<E> box) read,
  ) async {
    final name = boxNameFor(baseName, boxSuffix);
    final box = await _boxSetLock.synchronized(
      () async =>
          await Hive.boxExists(name) ? await _acquireScopedBox<E>(name) : null,
    );
    if (box == null) return null;
    try {
      return read(box);
    } finally {
      await _releaseScopedBox<E>(baseName, boxSuffix);
    }
  }

  /// Permanently removes the box-set belonging to [boxSuffix] from disk.
  /// The profile must not be active (close its boxes by switching away
  /// first). The global cache and profile-registry boxes are never
  /// touched here.
  Future<void> deleteProfileBoxes(String boxSuffix) async {
    _otherProfilesRevision++;
    await _boxSetLock.synchronized(() async {
      for (final base in perProfileBoxNames) {
        await Hive.deleteBoxFromDisk(boxNameFor(base, boxSuffix));
      }
    });
  }

  static void _registerAdapters() {
    if (_adaptersRegistered) return;
    Hive.registerAdapters();
    _adaptersRegistered = true;
  }

  // Lower case, as Hive names the files.
  static final _boxFileNames = [
    ...perProfileBoxNames,
    profileBoxName,
    cachedOffMealBoxName,
    cachedOffMealTimestampsBoxName,
    appConfigBoxName,
    customMealBoxName,
    recipeBoxName,
    customActivityTemplateBoxName,
  ].map((name) => name.toLowerCase()).toList(growable: false);

  /// Whether [encryptionKey] opens every box file with data in [directory],
  /// and there is at least one. Works on copies in memory, so a wrong key
  /// cannot touch the files. Any doubt counts as no: a key accepted for only
  /// some of the boxes would go on to write into the others.
  static Future<bool> opensExistingBoxes(
    Uint8List encryptionKey,
    Directory directory,
  ) async {
    _registerAdapters();
    final cipher = HiveAesCipher(encryptionKey);
    var opened = false;
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final fileName = entity.uri.pathSegments.last.toLowerCase();
      if (!fileName.endsWith('.hive')) continue;
      final name = fileName.substring(0, fileName.length - '.hive'.length);
      if (!_boxFileNames.any((b) => name == b || name.startsWith('${b}_'))) {
        continue;
      }
      final bytes = await entity.readAsBytes();
      if (bytes.isEmpty) continue;
      try {
        final box = await Hive.openBox<dynamic>(
          'keycheck_$name',
          bytes: bytes,
          encryptionCipher: cipher,
          crashRecovery: false,
        );
        await box.close();
      } catch (_) {
        return false;
      }
      opened = true;
    }
    return opened;
  }

  static List<int> generateNewHiveEncryptionKey() => Hive.generateSecureKey();
}
