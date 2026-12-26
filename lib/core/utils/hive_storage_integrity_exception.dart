import 'package:opennutritracker/core/utils/hive_box_recovery.dart';

/// Thrown when local Hive data cannot be opened safely — most often because
/// the AES key is missing/empty in secure storage while non-empty `*.hive`
/// files still exist, or because the key no longer decrypts the on-disk
/// frames.
///
/// Intentionally distinct from a generic [StateError] so bootstrap can
/// classify key-loss / decrypt failures without mistaking them for ordinary
/// bugs. Callers must not mint a new key or enable Hive crash recovery in
/// response; either would silently wipe user data. The one exception is
/// [recover], which keeps a copy of the damaged files first.
class HiveStorageIntegrityException implements Exception {
  HiveStorageIntegrityException(
    this.code,
    this.message, {
    this.cause,
    this.damagedBoxes = const [],
    this.recover,
  });

  /// Stable machine-readable reason for logs and (post-consent) diagnostics.
  final String code;
  final String message;
  final Object? cause;

  /// Set only for [boxDamagedAtEnd]: the boxes [recover] would cut, and how
  /// much of each it keeps.
  final List<DamagedHiveBox> damagedBoxes;

  /// Set only for [boxDamagedAtEnd]: copies the damaged box files aside and
  /// cuts each box at its first bad frame, keeping everything before it.
  final Future<HiveRecoveryResult> Function()? recover;

  factory HiveStorageIntegrityException.emptyKey() =>
      HiveStorageIntegrityException(
        'hive_encryption_key_empty',
        'Hive encryption key is present in secure storage but empty. '
            'Refusing to open or recreate the local database.',
      );

  factory HiveStorageIntegrityException.missingKeyWithExistingData() =>
      HiveStorageIntegrityException(
        'hive_encryption_key_missing_with_existing_data',
        'Hive encryption key is missing from secure storage, but non-empty '
            'Hive database files already exist. Refusing to generate a new key '
            'because that would silently wipe local user data.',
      );

  factory HiveStorageIntegrityException.malformedKey(Object cause) =>
      HiveStorageIntegrityException(
        'hive_encryption_key_malformed',
        'Hive encryption key in secure storage is not valid base64url. '
            'Refusing to open or recreate the local database.',
        cause: cause,
      );

  factory HiveStorageIntegrityException.unreadableKey(Object cause) =>
      HiveStorageIntegrityException(
        'hive_encryption_key_unreadable',
        'Hive encryption key is present in secure storage but cannot be '
            'decrypted, and no earlier copy of it opens the local database. '
            'Refusing to replace it.',
        cause: cause,
      );

  factory HiveStorageIntegrityException.unreadableProfile(Object cause) =>
      HiveStorageIntegrityException(
        'active_profile_unreadable',
        'The active profile in secure storage cannot be decrypted. Leaving it '
            'and the local database untouched.',
        cause: cause,
      );

  factory HiveStorageIntegrityException.storageUnavailable(Object cause) =>
      HiveStorageIntegrityException(
        'secure_storage_unavailable',
        'Secure storage could not be read or written. Leaving the local '
            'database untouched.',
        cause: cause,
      );

  factory HiveStorageIntegrityException.legacyCopyMismatch(
    List<String> keys, {
    Object? cause,
  }) =>
      HiveStorageIntegrityException(
        'secure_storage_legacy_copy_mismatch',
        'Copying the secure-storage entries of an earlier release into the '
            'namespaced store did not read back identically for '
            '${keys.join(', ')}. The partial copy was removed and the legacy entries left in '
            'place; refusing to open the local database from either.',
        cause: cause,
      );

  factory HiveStorageIntegrityException.legacyCopyFailed(Object cause) =>
      HiveStorageIntegrityException(
        'secure_storage_legacy_copy_failed',
        'Reading or copying the secure-storage entries of an earlier release '
            'failed. The legacy entries were left in place and no new key was '
            'created; refusing to open the local database without its key.',
        cause: cause,
      );

  factory HiveStorageIntegrityException.wrongKeyOrCorrupted(Object cause) =>
      HiveStorageIntegrityException(
        'hive_wrong_key_or_corrupted',
        'Failed to open an encrypted Hive box (wrong key or corrupted frames). '
            'Leaving the on-disk files untouched.',
        cause: cause,
      );

  factory HiveStorageIntegrityException.boxDamagedAtEnd(
    Object cause, {
    required List<DamagedHiveBox> damagedBoxes,
    required Future<HiveRecoveryResult> Function() recover,
  }) => HiveStorageIntegrityException(
    'hive_box_damaged_at_end',
    'An encrypted Hive box reads with the current key up to a damaged end, '
        'most likely writes lost to a power cut. Leaving the on-disk files '
        'untouched.',
    cause: cause,
    damagedBoxes: damagedBoxes,
    recover: recover,
  );

  @override
  String toString() {
    final causeSuffix = cause == null ? '' : ' (cause: $cause)';
    return 'HiveStorageIntegrityException($code): $message$causeSuffix';
  }
}
