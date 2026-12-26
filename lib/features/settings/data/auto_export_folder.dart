import 'package:flutter/services.dart';
import 'package:opennutritracker/features/settings/domain/entity/auto_export_settings_entity.dart';

/// The folder could not be used; [error] says why.
class AutoExportFolderException implements Exception {
  final AutoExportError error;

  const AutoExportFolderException(this.error);

  @override
  String toString() => 'AutoExportFolderException(${error.code})';
}

/// Access to the one folder the user picked for the automatic export.
///
/// Files are addressed by exact name, and every method that takes a folder
/// throws an [AutoExportFolderException] when it cannot do its work.
abstract class AutoExportFolder {
  /// Opens the system's folder picker and keeps access to the folder the
  /// user picks. Null when they cancel.
  Future<({String folder, String name})?> pick();

  /// Gives up the access [pick] kept. Files stay as they are.
  Future<void> release(String folder);

  /// Which of [names] exist in the folder.
  Future<Set<String>> list(String folder, Set<String> names);

  /// Creates the file and returns once all of [bytes] is stored.
  Future<void> create(String folder, String name, Uint8List bytes);

  /// Fails rather than replacing a file already called [to].
  Future<void> rename(String folder, String from, String to);

  /// Does nothing when the file is not there.
  Future<void> delete(String folder, String name);
}

/// Android's Storage Access Framework, through `AutoExportFolderChannel.kt`.
class AndroidAutoExportFolder implements AutoExportFolder {
  static const _channel = MethodChannel('com.opennutritracker/auto_export');

  const AndroidAutoExportFolder();

  @override
  Future<({String folder, String name})?> pick() async {
    final picked = await _invoke<Map<Object?, Object?>>('pick', const {});
    final folder = picked?['folder'];
    if (folder is! String) return null;
    return (folder: folder, name: picked?['name'] as String? ?? '');
  }

  @override
  Future<void> release(String folder) => _invoke('release', {'folder': folder});

  @override
  Future<Set<String>> list(String folder, Set<String> names) async {
    final found = await _invoke<List<Object?>>('list', {
      'folder': folder,
      'names': names.toList(),
    });
    return {...?found?.whereType<String>()};
  }

  @override
  Future<void> create(String folder, String name, Uint8List bytes) =>
      _invoke('create', {'folder': folder, 'name': name, 'bytes': bytes});

  @override
  Future<void> rename(String folder, String from, String to) =>
      _invoke('rename', {'folder': folder, 'from': from, 'to': to});

  @override
  Future<void> delete(String folder, String name) =>
      _invoke('delete', {'folder': folder, 'name': name});

  Future<T?> _invoke<T>(String method, Map<String, Object> arguments) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (error) {
      throw AutoExportFolderException(AutoExportError.fromCode(error.code));
    } on MissingPluginException {
      throw const AutoExportFolderException(AutoExportError.writeFailed);
    }
  }
}
