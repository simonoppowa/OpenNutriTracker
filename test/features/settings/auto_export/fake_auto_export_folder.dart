import 'dart:typed_data';

import 'package:opennutritracker/features/settings/data/auto_export_folder.dart';
import 'package:opennutritracker/features/settings/domain/entity/auto_export_settings_entity.dart';

/// Folders in memory. Like the real one it refuses to replace a file, and a
/// step can be made to fail, or the "app" to die after a number of steps.
class FakeAutoExportFolder implements AutoExportFolder {
  final folders = <String, Map<String, Uint8List>>{};
  final released = <String>[];
  final _granted = <String>{};

  /// Every step taken, e.g. `create a.zip.part`.
  final steps = <String>[];

  /// The folder the user picks next; null cancels the picker.
  String? nextPick;

  /// Fails the steps whose text starts with a key.
  final failures = <String, AutoExportError>{};

  /// Steps that are done but reported as failed, as after a timeout.
  final doneTooLate = <String>{};

  /// Every step after this many more fails, as if the process were gone.
  int? stepsUntilKilled;

  /// Runs before a file is created, to let something else happen meanwhile.
  Future<void> Function()? onCreate;

  Map<String, Uint8List> _step(String folder, String step) {
    final left = stepsUntilKilled;
    if (left != null) {
      if (left <= 0) throw StateError('the app was killed');
      stepsUntilKilled = left - 1;
    }
    for (final failure in failures.entries) {
      if (step.startsWith(failure.key)) {
        throw AutoExportFolderException(failure.value);
      }
    }
    if (released.contains(folder) && !_granted.contains(folder)) {
      throw const AutoExportFolderException(AutoExportError.accessLost);
    }
    steps.add(step);
    final files = folders[folder];
    if (files == null) {
      throw const AutoExportFolderException(AutoExportError.folderMissing);
    }
    return files;
  }

  @override
  Future<({String folder, String name})?> pick() async {
    final folder = nextPick;
    if (folder == null) return null;
    folders.putIfAbsent(folder, () => {});
    _granted.add(folder);
    return (folder: folder, name: 'name of $folder');
  }

  @override
  Future<void> release(String folder) async {
    released.add(folder);
    _granted.remove(folder);
  }

  /// What a renamed folder is called now.
  final renamed = <String, String>{};

  @override
  Future<String?> currentName(String folder) async {
    _step(folder, 'name');
    return renamed[folder];
  }

  /// How many exports run with the request to let them finish.
  int keptRunning = 0;

  @override
  Future<void> keepRunning(Future<void> Function() work) async {
    keptRunning++;
    try {
      await work();
    } finally {
      keptRunning--;
    }
  }

  @override
  Future<Set<String>> list(String folder, Set<String> names) async =>
      _step(folder, 'list').keys.toSet().intersection(names);

  @override
  Future<void> create(String folder, String name, Uint8List bytes) async {
    await onCreate?.call();
    final files = _step(folder, 'create $name');
    if (files.containsKey(name)) {
      throw const AutoExportFolderException(AutoExportError.writeFailed);
    }
    files[name] = bytes;
  }

  @override
  Future<void> rename(String folder, String from, String to) async {
    final files = _step(folder, 'rename $from $to');
    if (files.containsKey(to) || !files.containsKey(from)) {
      throw const AutoExportFolderException(AutoExportError.writeFailed);
    }
    files[to] = files.remove(from)!;
    if (doneTooLate.contains('rename $from $to')) {
      throw const AutoExportFolderException(AutoExportError.writeFailed);
    }
  }

  @override
  Future<void> delete(String folder, String name) async {
    _step(folder, 'delete $name').remove(name);
  }
}
