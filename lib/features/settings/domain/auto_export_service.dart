import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/settings/data/auto_export_folder.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_file_writer.dart';
import 'package:opennutritracker/features/settings/domain/entity/auto_export_settings_entity.dart';
import 'package:synchronized/synchronized.dart';

/// Where an automatic export writes to. Each target has its own pair of
/// settings in the profile's config, so each is on or off by itself.
enum AutoExportTarget {
  /// A folder on the device (#1356).
  folder,

  /// A folder on the user's own WebDAV server (#585).
  server;

  /// What [AutoExportFolder] knows the place by; null while this is off.
  String? folderIn(ConfigDBO config) => switch (this) {
    folder => config.autoExportFolder,
    server => config.autoExportServer,
  };

  AutoExportSettingsEntity read(ConfigDBO config) =>
      AutoExportSettingsEntity.fromStored(folderIn(config), switch (this) {
        folder => config.autoExportState,
        server => config.autoExportServerState,
      });

  Future<void> store(ConfigDataSource config, AutoExportSettingsEntity next) =>
      switch (this) {
        folder => config.setAutoExport(next.folder, next.toStoredState()),
        server => config.setAutoExportServer(next.folder, next.toStoredState()),
      };
}

/// Keeps an up-to-date export of the active profile in the folder that
/// profile picked, for Syncthing or a similar tool to copy (#1356). One way
/// only: nothing in the folder is ever read back into the app.
///
/// **When.** A change to the exported data marks the export as pending and
/// starts [quietPeriod] over; the export runs once changes stop for that
/// long, or at once when the app leaves the foreground. Building it reads
/// the whole diary under the tracked-day lock, so running it per change
/// would sit in the way of someone logging several foods in a row. While
/// nothing changes there is no timer and no work, except for one check after
/// a start or a switch when there are several profiles. The pending mark is
/// stored, so an app killed in between exports on its next start.
///
/// **Which profile.** Only the active one: its boxes are the open ones. The
/// folder is stored with the profile, and an export during which the profile
/// was switched is dropped, so one profile's diary is never paired with
/// another one's folder.
///
/// **Failures** keep the last good file (see [AutoExportFileWriter]), are
/// stored for the settings page, and are tried again after the next change,
/// on the next return to the app or when the user asks.
class AutoExportService extends ChangeNotifier {
  static final _log = Logger('AutoExportService');

  /// iOS needs its own folder access (security-scoped bookmarks).
  static bool get isSupported => Platform.isAndroid;

  static const _switchPatience = Duration(seconds: 5);

  final HiveDBProvider _hive;
  final ConfigDataSource _config;
  final ProfileRepository _profiles;
  final AutoExportFolder _folder;
  final AutoExportFileWriter _writer;

  /// The JSON bundle of Settings → Export for the active profile.
  final Future<Archive> Function() _assembleArchive;
  final AutoExportTarget target;
  final Duration quietPeriod;

  /// One export at a time. Never taken while holding the tracked-day lock.
  final _running = Lock();

  /// Where [start] ran. Timers and box listeners are created in it: a
  /// profile switch notifies from inside the reentrant tracked-day lock, and
  /// a callback born in that zone would count as holding it for ever.
  Zone _zone = Zone.current;

  final _boxes = <StreamSubscription<BoxEvent>>[];
  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  bool _started = false;
  bool _isExporting = false;

  /// Counts changes, so one that lands while an export runs stays pending.
  int _changes = 0;
  String? _exportedConfig;
  AutoExportSettingsEntity _settings = const AutoExportSettingsEntity();

  AutoExportService(
    this._hive,
    this._config,
    this._profiles,
    this._folder,
    this._assembleArchive, {
    this.target = AutoExportTarget.folder,
    this.quietPeriod = const Duration(seconds: 15),
  }) : _writer = AutoExportFileWriter(_folder);

  /// The active profile's automatic export.
  AutoExportSettingsEntity get settings => _settings;

  bool get isExporting => _isExporting;

  /// Follows the active profile from here on. Called once at app start.
  void start() {
    if (_started) return;
    _started = true;
    _zone = Zone.current;
    _hive.addListener(_followActiveProfile);
    _lifecycle = AppLifecycleListener(
      onHide: () => unawaited(_exportIfPending()),
      onResume: () {
        if (_settings.isEnabled && _settings.pending) _schedule();
      },
    );
    _followActiveProfile();
  }

  @override
  void dispose() {
    _hive.removeListener(_followActiveProfile);
    _lifecycle?.dispose();
    _timer?.cancel();
    _stopWatching();
    super.dispose();
  }

  void _followActiveProfile() => _zone.run(() {
    _timer?.cancel();
    _settings = _read();
    _watch();
    notifyListeners();
    // With several profiles, meals sent to this one and changes to the
    // shared recipes were made while it was not watched. The export compares
    // the content, so it writes nothing if there were none.
    if (_settings.isEnabled &&
        (_settings.pending || _profiles.getAllProfiles().length > 1)) {
      _schedule();
    }
  });

  AutoExportSettingsEntity _read() => target.read(_config.getConfigNow());

  /// Stores a change to [profileId]'s export, unless another profile has
  /// become the active one.
  Future<void> _save(
    String profileId,
    AutoExportSettingsEntity Function(AutoExportSettingsEntity current) change,
  ) => withTrackedDayLock(() async {
    if (_hive.activeProfileId != profileId) return;
    final current = _read();
    final next = change(current);
    if (next != current) {
      await target.store(_config, next);
    }
    _settings = next;
    notifyListeners();
  });

  // --- What the user does -------------------------------------------------

  /// Asks for a folder, and exports to it at once so that a folder that does
  /// not work shows right away. Changes nothing when the user cancels.
  Future<void> chooseFolder() async {
    final profileId = _hive.activeProfileId;
    final picked = await _folder.pick();
    if (picked != null && await use(profileId, picked)) await exportNow();
  }

  /// Exports to [picked] from here on. False when that did not happen,
  /// because [profileId] is no longer the active profile or [isWanted] says
  /// no at the moment of storing it.
  @protected
  Future<bool> use(
    String profileId,
    ({String folder, String name}) picked, {
    bool Function()? isWanted,
  }) async {
    final previous = _settings.folder;
    await _save(
      profileId,
      (current) => isWanted?.call() ?? true
          ? AutoExportSettingsEntity(
              folder: picked.folder,
              folderName: picked.name,
              fileName: current.fileName ?? _newFileName(),
              pending: true,
            )
          : current,
    );
    if (_settings.folder != picked.folder) return false;
    if (previous != null && previous != picked.folder) {
      _releaseWhenIdle(previous);
    }
    _zone.run(_watch);
    return true;
  }

  /// Exports without waiting for a change, even if the content is the same:
  /// the user may have removed the file.
  Future<void> exportNow() => _export(force: true);

  /// Switches the export off for the active profile and gives up the access
  /// to its folder. The exported file stays.
  Future<void> turnOff() async {
    _timer?.cancel();
    _stopWatching();
    String? folder;
    await _save(_hive.activeProfileId, (current) {
      folder = current.folder;
      return current.turnedOff();
    });
    if (folder != null) _releaseWhenIdle(folder!);
  }

  // --- Hooks for the profile use cases ------------------------------------

  /// Exports a waiting change while [HiveDBProvider] still has the outgoing
  /// profile open. Gives up after a few seconds rather than hold the switch;
  /// the change then stays pending for that profile's next turn.
  Future<void> beforeProfileSwitch() => _exportIfPending().timeout(
    _switchPatience,
    onTimeout: () => _log.info('Switching profiles before the export ended'),
  );

  /// Switches the export off for the active profile, which is about to be
  /// reset. Never throws: the reset may not fail over this.
  Future<void> forgetActiveProfile() async {
    try {
      await turnOff();
    } catch (error, stackTrace) {
      _log.warning('Could not switch off an export', error, stackTrace);
    }
  }

  /// Gives up the folder of a profile that is about to be deleted, and
  /// switches its export off if it is the active one; the setting itself goes
  /// with the profile's boxes. Never throws, like [forgetActiveProfile].
  Future<void> forgetProfile(ProfileEntity profile) async {
    try {
      if (profile.id == _hive.activeProfileId) {
        await turnOff();
        return;
      }
      final folder = await withTrackedDayLock(() => _folderOf(profile));
      if (folder != null) {
        _releaseWhenIdle(folder, except: profile.id);
      }
    } catch (error, stackTrace) {
      _log.warning('Could not switch off an export', error, stackTrace);
    }
  }

  /// Gives up a folder once no export is writing: without the access, a
  /// replacement caught half-way could neither finish nor put the last file
  /// back. Not awaited, because a slow folder may not hold up a reset.
  void _releaseWhenIdle(String folder, {String? except}) => _zone.run(
    () => unawaited(
      _running.synchronized(() => _releaseIfUnused(folder, except: except)),
    ),
  );

  /// Two profiles may have picked the same folder, and Android keeps one
  /// access per folder rather than one per profile.
  Future<void> _releaseIfUnused(String folder, {String? except}) async {
    try {
      final inUse = await withTrackedDayLock(() async {
        for (final profile in _profiles.getAllProfiles()) {
          if (profile.id == except) continue;
          if (await _folderOf(profile) == folder) return true;
        }
        return false;
      });
      if (!inUse) await _folder.release(folder);
    } catch (error, stackTrace) {
      _log.warning('Could not release an export folder', error, stackTrace);
    }
  }

  Future<String?> _folderOf(ProfileEntity profile) async {
    if (profile.id == _hive.activeProfileId) return _read().folder;
    const base = HiveDBProvider.configBoxName;
    final name = HiveDBProvider.boxNameFor(base, profile.boxSuffix);
    final wasOpen = Hive.isBoxOpen(name);
    final box = await _hive.openScopedBox<ConfigDBO>(base, profile.boxSuffix);
    try {
      final config = box.values.firstOrNull;
      return config == null ? null : target.folderIn(config);
    } finally {
      if (!wasOpen) {
        await _hive.closeScopedBox<ConfigDBO>(base, profile.boxSuffix);
      }
    }
  }

  // --- Noticing changes ---------------------------------------------------

  /// Listens to every box the JSON export reads.
  void _watch() {
    _stopWatching();
    if (!_settings.isEnabled) return;
    _exportedConfig = _exportedPartOfConfig();
    for (final box in <Box<dynamic>>[
      _hive.intakeBox,
      _hive.userActivityBox,
      _hive.userBox,
      _hive.trackedDayBox,
      _hive.weightLogBox,
      _hive.waistLogBox,
      _hive.bodyFatLogBox,
      _hive.favouriteMealBox,
      _hive.recipeBox,
      _hive.customMealBox,
      _hive.customActivityTemplateBox,
      _hive.customTrackerBox,
      _hive.customTrackerEventBox,
    ]) {
      _boxes.add(box.watch().listen((_) => _onChange()));
    }
    _boxes.add(
      _hive.configBox.watch().listen((_) {
        final exported = _exportedPartOfConfig();
        if (exported == _exportedConfig) return;
        _exportedConfig = exported;
        _onChange();
      }),
    );
  }

  void _stopWatching() {
    for (final box in _boxes) {
      unawaited(box.cancel());
    }
    _boxes.clear();
  }

  /// The profile's config without what an export never carries but every
  /// export, workout import or export to the health app writes. Everything
  /// else counts, so that a setting the export starts to include is not
  /// forgotten here; the content comparison sorts out the ones it does not
  /// include.
  String _exportedPartOfConfig() => jsonEncode(
    _config.getConfigNow().toJson()
      ..remove('autoExportFolder')
      ..remove('autoExportState')
      ..remove('autoExportServer')
      ..remove('autoExportServerState')
      ..remove('healthLastImportAt')
      ..remove('healthExportEnabled')
      ..remove('healthLastExportAt')
      ..remove('healthExportedDays'),
  );

  void _onChange() {
    if (!_settings.isEnabled) return;
    _changes++;
    _markPending();
    _schedule();
  }

  void _markPending() {
    if (_settings.pending) return;
    // Set here as well as in the store, so a burst stores it once and an
    // app sent to the background right now still sees it.
    _settings = _settings.markPending();
    unawaited(
      _save(
        _hive.activeProfileId,
        (current) => current.isEnabled ? current.markPending() : current,
      ).catchError((Object error, StackTrace stackTrace) {
        _log.warning('Could not mark the export', error, stackTrace);
      }),
    );
  }

  void _schedule() {
    _timer?.cancel();
    _timer = _zone.run(
      () => Timer(quietPeriod, () => unawaited(_export(force: false))),
    );
  }

  Future<void> _exportIfPending() async {
    if (_settings.isEnabled && _settings.pending) await _export(force: false);
  }

  // --- Exporting ----------------------------------------------------------

  /// Never throws; the outcome is in [settings].
  Future<void> _export({
    required bool force,
  }) => _running.synchronized(() async {
    _timer?.cancel();
    final stamp = ProfileStamp.now();
    // A switch is under way: the profile it opens schedules its own export.
    if (!stamp.isCurrent) return;
    final profileId = _hive.activeProfileId;
    String? folder;
    int? seen;
    try {
      _setExporting(true);
      final settings = _read();
      final name = settings.fileName;
      if (!settings.isEnabled || name == null) return;
      // The same login would only be refused again.
      if (!force && settings.lastError == AutoExportError.loginRefused) return;
      folder = settings.folder;
      final failedBefore = settings.lastError != null;
      // Cheap next to building the export, which a folder that is still
      // broken would otherwise cost on every return to the app.
      if (failedBefore) await _folder.list(folder!, {name});

      // Not inside the tracked-day lock: the export takes it for the diary
      // but reads the photos after it, and logging should not wait for them.
      seen = _changes;
      final data = await _assembleArchive();
      if (!stamp.isCurrent) return;

      // After a failure only a written file proves that the folder works.
      final known = force || failedBefore ? null : settings.contentId;
      final packed = await packAutoExport(data, known);
      final bytes = packed.zip;
      if (bytes != null) {
        await _save(
          profileId,
          (current) => current.folder == folder ? current.writing() : current,
        );
        // Turned off, reset, or moved to another folder in the meantime.
        if (!_isCurrent(profileId, folder)) return;
        await _writer.replace(folder!, name, bytes);
      }
      await _save(profileId, (current) {
        if (current.folder != folder) return current;
        return current.succeeded(
          at: bytes == null
              ? current.lastSuccess ?? DateTime.now()
              : DateTime.now(),
          contentId: packed.contentId,
          pending: _changes != seen,
        );
      });
      // A change while that was being stored found the export still marked.
      if (_changes != seen && _isCurrent(profileId, folder)) _markPending();
    } catch (error, stackTrace) {
      final reason = error is AutoExportFolderException
          ? error.error
          : AutoExportError.exportFailed;
      _log.warning('Automatic export failed: ${reason.code}', null, stackTrace);
      await _saveFailure(profileId, folder, reason);
    } finally {
      _setExporting(false);
    }
  });

  Future<void> _saveFailure(
    String profileId,
    String? folder,
    AutoExportError reason,
  ) async {
    try {
      await _save(
        profileId,
        (current) => current.isEnabled && current.folder == folder
            ? current.failed(reason)
            : current,
      );
    } catch (error, stackTrace) {
      _log.severe('Could not store a failed export', error, stackTrace);
    }
  }

  bool _isCurrent(String profileId, String? folder) =>
      _hive.activeProfileId == profileId && _settings.folder == folder;

  void _setExporting(bool value) {
    _isExporting = value;
    notifyListeners();
  }
}

/// Zips [archive] the way the manual export does, off the UI isolate, unless
/// its content is the one [knownContentId] stands for.
///
/// The id covers names and content but not the zip itself, whose timestamps
/// differ every time.
Future<({String contentId, Uint8List? zip})> packAutoExport(
  Archive archive,
  String? knownContentId,
) => Isolate.run(() {
  var crc = 0;
  var length = 0;
  for (final file in archive.files) {
    final name = utf8.encode(file.name);
    final content = file.readBytes() ?? Uint8List(0);
    crc = getCrc32(content, getCrc32(name, crc));
    length += content.length;
  }
  final contentId = '${archive.length}-$length-$crc';
  if (contentId == knownContentId) return (contentId: contentId, zip: null);
  final zip = Uint8List.fromList(ZipEncoder().encode(archive));
  return (contentId: contentId, zip: zip);
});

/// Random, so that two devices sharing one folder write two files and the
/// name cannot belong to a file someone else put there.
String _newFileName() {
  final random = IdGenerator.getUniqueID().substring(0, 8);
  return 'opennutritracker-export-$random.zip';
}
