import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hive_ce/hive_ce.dart';

/// Why the app could not start, for every reason other than the damaged or
/// undecryptable data of `HiveStorageIntegrityException`. None of these says
/// anything about the state of the data.
enum StartupFailure {
  databaseInUse('startup_database_in_use'),
  fileAccessDenied('startup_file_access_denied'),
  diskFull('startup_disk_full'),
  fileError('startup_file_error'),
  secureStorage('startup_secure_storage_failed'),
  platformError('startup_platform_error'),
  unknownRecordType('startup_unknown_record_type'),
  other('startup_failed');

  const StartupFailure(this.code);

  /// Stable, for logs and bug reports.
  final String code;

  factory StartupFailure.of(Object error) => switch (error) {
    PathAccessException() => fileAccessDenied,
    // ENOSPC, the same number on Android and iOS.
    FileSystemException(osError: OSError(errorCode: 28)) => diskFull,
    // EAGAIN, what a refused file lock gives: 11 on Android, 35 on iOS.
    FileSystemException(osError: OSError(errorCode: 11 || 35)) => databaseInUse,
    FileSystemException() => fileError,
    // The codes flutter_secure_storage uses on Android and on iOS.
    PlatformException(
      code: 'Exception encountered' || 'Unexpected security result code',
    ) =>
      secureStorage,
    PlatformException() => platformError,
    // Hive has no type or code for this.
    HiveError(:final message) when message.contains('unknown typeId') =>
      unknownRecordType,
    _ => other,
  };
}
