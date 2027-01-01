import 'package:equatable/equatable.dart';

/// Why the last automatic export did not reach the folder.
enum AutoExportError {
  /// The app may no longer write to the folder.
  accessLost('access_lost'),

  /// The folder was deleted or its storage was removed.
  folderMissing('folder_missing'),

  storageFull('storage_full'),

  /// This device has no app to pick a folder with.
  noFolderPicker('no_folder_picker'),

  /// The folder's app cannot rename files, so a finished export could not
  /// take the old one's place safely.
  unsupportedFolder('unsupported_folder'),

  /// Any other failure while writing.
  writeFailed('write_failed'),

  // From here on only for a server (#585).

  /// The server did not take the login, or it is no longer on this device.
  /// Not tried again by itself: servers lock out who keeps failing.
  loginRefused('login_refused'),

  /// The server wants another kind of login than a name and a password.
  loginNotSupported('login_not_supported'),
  unreachable('unreachable'),
  timeout('timeout'),
  certificate('certificate'),

  /// `http` to an address that is not private.
  insecureDestination('insecure_destination'),
  redirected('redirected'),

  /// Something answered, but not the way WebDAV does.
  notWebDav('not_web_dav'),

  /// The server takes no file of this size.
  fileTooLarge('file_too_large'),
  serverError('server_error'),

  /// The export could not be built, or its outcome could not be stored.
  exportFailed('export_failed');

  /// The code the platform side reports and the config stores.
  final String code;

  const AutoExportError(this.code);

  /// An unknown code still is a failure, so it reads as [writeFailed].
  static AutoExportError fromCode(String code) => values.firstWhere(
    (error) => error.code == code,
    orElse: () => writeFailed,
  );
}

/// One profile's automatic export (#1356) to one target: the folder, and how
/// it is doing.
class AutoExportSettingsEntity extends Equatable {
  /// The folder's URI; null while the export is off.
  final String? folder;

  /// What the system calls the folder, for the settings page.
  final String? folderName;

  /// The file this profile writes. Kept while the export is off, so turning
  /// it on again continues the same file instead of leaving a stale one.
  final String? fileName;

  final DateTime? lastSuccess;
  final AutoExportError? lastError;

  /// Whether a change has not reached the folder yet. Stored, so a change
  /// survives the app being killed before its export ran.
  final bool pending;

  /// Identifies the content of the last written file, so that an export with
  /// the same content is not written, and not copied around, again.
  final String? contentId;

  const AutoExportSettingsEntity({
    this.folder,
    this.folderName,
    this.fileName,
    this.lastSuccess,
    this.lastError,
    this.pending = false,
    this.contentId,
  });

  bool get isEnabled => folder != null;

  /// Tolerates anything a stored map may hold: a value that does not parse
  /// reads as absent.
  factory AutoExportSettingsEntity.fromStored(
    String? folder,
    Map<String, String>? state,
  ) {
    final error = state?['error'];
    return AutoExportSettingsEntity(
      folder: folder == null || folder.isEmpty ? null : folder,
      folderName: state?['folderName'],
      fileName: state?['fileName'],
      lastSuccess: DateTime.tryParse(state?['lastSuccess'] ?? ''),
      lastError: error == null ? null : AutoExportError.fromCode(error),
      pending: state?['pending'] == 'true',
      contentId: state?['contentId'],
    );
  }

  /// Null when there is nothing to store.
  Map<String, String>? toStoredState() {
    final state = {
      'folderName': ?folderName,
      'fileName': ?fileName,
      'lastSuccess': ?lastSuccess?.toIso8601String(),
      'error': ?lastError?.code,
      if (pending) 'pending': 'true',
      'contentId': ?contentId,
    };
    return state.isEmpty ? null : state;
  }

  AutoExportSettingsEntity markPending() => AutoExportSettingsEntity(
    folder: folder,
    folderName: folderName,
    fileName: fileName,
    lastSuccess: lastSuccess,
    lastError: lastError,
    pending: true,
    contentId: contentId,
  );

  /// The file is about to be replaced. Until [succeeded], the app may be
  /// killed or the profile switched at any point, so the export counts as
  /// waiting and the content in the folder as unknown.
  AutoExportSettingsEntity writing() => AutoExportSettingsEntity(
    folder: folder,
    folderName: folderName,
    fileName: fileName,
    lastSuccess: lastSuccess,
    lastError: lastError,
    pending: true,
  );

  /// The export failed: the last success stays, and the change still waits.
  AutoExportSettingsEntity failed(AutoExportError error) =>
      AutoExportSettingsEntity(
        folder: folder,
        folderName: folderName,
        fileName: fileName,
        lastSuccess: lastSuccess,
        lastError: error,
        pending: true,
        contentId: contentId,
      );

  AutoExportSettingsEntity succeeded({
    required DateTime at,
    required String contentId,
    required bool pending,
  }) => AutoExportSettingsEntity(
    folder: folder,
    folderName: folderName,
    fileName: fileName,
    lastSuccess: at,
    pending: pending,
    contentId: contentId,
  );

  AutoExportSettingsEntity turnedOff() =>
      AutoExportSettingsEntity(fileName: fileName);

  @override
  List<Object?> get props => [
    folder,
    folderName,
    fileName,
    lastSuccess,
    lastError,
    pending,
    contentId,
  ];
}
