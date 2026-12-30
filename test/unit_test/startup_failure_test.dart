import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:opennutritracker/core/utils/startup_failure.dart';

void main() {
  FileSystemException fileError(int errno) =>
      FileSystemException('failed', '/data/box.hive', OSError('', errno));

  test('every error has one code, whatever the platform calls it', () {
    for (final (error, code) in <(Object, String)>[
      // EAGAIN on Android, then on iOS.
      (fileError(11), 'startup_database_in_use'),
      (fileError(35), 'startup_database_in_use'),
      (
        const PathAccessException('/data/box.hive', OSError('', 13)),
        'startup_file_access_denied',
      ),
      (fileError(28), 'startup_disk_full'),
      (fileError(5), 'startup_file_error'),
      (const FileSystemException('failed'), 'startup_file_error'),
      // flutter_secure_storage on Android, then on iOS.
      (
        PlatformException(code: 'Exception encountered'),
        'startup_secure_storage_failed',
      ),
      (
        PlatformException(code: 'Unexpected security result code'),
        'startup_secure_storage_failed',
      ),
      (PlatformException(code: 'channel-error'), 'startup_platform_error'),
      (
        HiveError('Cannot read, unknown typeId: 99. Did you forget ...'),
        'startup_unknown_record_type',
      ),
      (HiveError('Box has already been closed.'), 'startup_failed'),
      (StateError('anything else'), 'startup_failed'),
    ]) {
      expect(StartupFailure.of(error).code, code, reason: '$error');
    }
  });
}
