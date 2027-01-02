import 'dart:async';

import 'package:flutter/foundation.dart';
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

  /// What the folder is called now, where the access follows a folder that
  /// was renamed or moved; null where it does not.
  Future<String?> currentName(String folder);

  /// Runs [work] and asks the system to let it finish if the user leaves the
  /// app meanwhile. Not a promise: [work] may still be cut off at any point.
  /// Calls may overlap.
  Future<void> keepRunning(Future<void> Function() work);

  /// Which of [names] exist in the folder.
  Future<Set<String>> list(String folder, Set<String> names);

  /// Creates the file and returns once all of [bytes] is stored.
  Future<void> create(String folder, String name, Uint8List bytes);

  /// Fails rather than replacing a file already called [to].
  Future<void> rename(String folder, String from, String to);

  /// Does nothing when the file is not there.
  Future<void> delete(String folder, String name);
}

/// Android's Storage Access Framework, through `AutoExportFolderChannel.kt`,
/// and iOS's document picker, through `AutoExportFolderChannel.swift`.
class PlatformAutoExportFolder implements AutoExportFolder {
  static const _channel = MethodChannel('com.opennutritracker/auto_export');

  /// How long the folder's app may take for one step. Long enough for a
  /// large export on slow storage: this is for one that never answers, which
  /// would hold up every later export. A step that ends after it does no
  /// harm, since the platform side runs one after the other.
  static const _patience = Duration(minutes: 2);

  const PlatformAutoExportFolder();

  static bool get _isIOS => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Future<({String folder, String name})?> pick() async {
    final picked = await _invoke<Map<Object?, Object?>>(
      'pick',
      const {},
      patience: null,
    );
    final folder = picked?['folder'];
    if (folder is! String) return null;
    return (folder: folder, name: picked?['name'] as String? ?? '');
  }

  @override
  Future<void> release(String folder) => _invoke('release', {'folder': folder});

  // Android's access is to a path: a renamed folder counts as missing there.
  @override
  Future<String?> currentName(String folder) async =>
      _isIOS ? await _invoke<String>('name', {'folder': folder}) : null;

  // iOS suspends an app within seconds of leaving the screen; Android lets a
  // write of this size finish.
  @override
  Future<void> keepRunning(Future<void> Function() work) async {
    if (!_isIOS) return work();
    await _bestEffort('keepRunning');
    try {
      await work();
    } finally {
      await _bestEffort('stopRunning');
    }
  }

  Future<void> _bestEffort(String method) async {
    try {
      await _invoke<void>(method, const {});
    } on AutoExportFolderException {
      // The export itself does not depend on it.
    }
  }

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

  Future<T?> _invoke<T>(
    String method,
    Map<String, Object> arguments, {
    Duration? patience = _patience,
  }) async {
    final answer = _channel.invokeMethod<T>(method, arguments);
    try {
      return await (patience == null ? answer : answer.timeout(patience));
    } on TimeoutException {
      throw const AutoExportFolderException(AutoExportError.writeFailed);
    } on PlatformException catch (error) {
      throw AutoExportFolderException(AutoExportError.fromCode(error.code));
    } on MissingPluginException {
      throw const AutoExportFolderException(AutoExportError.writeFailed);
    }
  }
}
