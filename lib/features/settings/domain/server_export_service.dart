import 'dart:async';
import 'dart:io' show Platform;

import 'package:archive/archive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/settings/data/web_dav_connection_storage.dart';
import 'package:opennutritracker/features/settings/data/web_dav_export_folder.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_service.dart';

/// The automatic export to the user's own Nextcloud or other WebDAV server
/// (#585), off by default. When it runs, how the file is replaced and how a
/// failure is kept are [AutoExportService]'s; this only adds the login.
///
/// The login is in the platform keystore. It is stored after a test found it
/// working, and removed when the export is turned off.
class ServerExportService extends AutoExportService {
  static bool get isSupported => Platform.isAndroid || Platform.isIOS;

  final HiveDBProvider _hive;
  final WebDavExportFolder _server;
  final WebDavConnectionStorage _connections;

  /// Raised when the connection changes or goes, so that a test started
  /// before does not turn the export on afterwards.
  int _generation = 0;

  ServerExportService(
    this._hive,
    ConfigDataSource config,
    ProfileRepository profiles,
    this._server,
    this._connections,
    Future<Archive> Function() assembleArchive, {
    super.quietPeriod,
  }) : super(
         _hive,
         config,
         profiles,
         _server,
         assembleArchive,
         target: AutoExportTarget.server,
       );

  /// The active profile's connection, or null.
  Future<WebDavConnection?> readConnection() =>
      _connections.read(_hive.activeProfileId);

  /// Whether the app would send to [url]: `http` only to private addresses.
  Future<bool> isAllowed(Uri url) => _server.isAllowed(url);

  /// Tests [connection] and, if it works, exports to it from here on, for the
  /// first time at once. Also replaces the connection of a profile that
  /// already exports to a server; a failed test leaves that one alone.
  ///
  /// Throws an `AutoExportFolderException` when the test fails.
  Future<void> connect(WebDavConnection connection) async {
    final profileId = _hive.activeProfileId;
    final generation = ++_generation;
    bool isWanted() => generation == _generation;

    await _server.test(connection);
    if (!isWanted() || _hive.activeProfileId != profileId) return;

    final handle = await _connections.write(profileId, connection);
    var stored = false;
    try {
      stored = await use(profileId, (
        folder: handle,
        name: connection.host,
      ), isWanted: isWanted);
    } finally {
      // Without the switch nothing would ever remove the login again.
      if (!stored) await _connections.delete(profileId);
    }
    // Not awaited: the page shows [isExporting].
    if (stored) unawaited(exportNow());
  }

  /// Switches the export off and removes the address and the login from this
  /// device. The file on the server stays. Throws when the keystore fails;
  /// the export is off all the same.
  @override
  Future<void> turnOff() async {
    _generation++;
    // Both at once, so that both are about the profile active now.
    await Future.wait([
      super.turnOff(),
      _connections.delete(_hive.activeProfileId),
    ]);
  }

  /// As for the folder, but not after a failure: a switch may not hang on a
  /// server that is off.
  @override
  Future<void> beforeProfileSwitch() async {
    if (settings.lastError == null) await super.beforeProfileSwitch();
  }
}
