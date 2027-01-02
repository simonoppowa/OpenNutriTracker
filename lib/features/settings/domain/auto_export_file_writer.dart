import 'dart:typed_data';

import 'package:opennutritracker/features/settings/data/auto_export_folder.dart';

/// Replaces the exported file without ever leaving a half-written one under
/// its real name.
///
/// The folder access has no atomic replace, so the steps are:
///
/// 1. write `<name>.part` completely,
/// 2. rename the current file to `<name>.old`,
/// 3. rename `<name>.part` to the real name,
/// 4. delete `<name>.old`.
///
/// A failure in step 1 leaves the current file alone; one in step 2 or 3
/// renames it back. An app killed between 2 and 3 leaves the last good file as
/// `.old`, and the next export puts it back before doing anything else. The
/// real name therefore only ever holds a file step 1 completed.
///
/// [AutoExportFolder] is only asked about these three names. They carry a
/// random part made for one profile, so they are this app's own files.
class AutoExportFileWriter {
  final AutoExportFolder _folder;

  const AutoExportFileWriter(this._folder);

  Future<void> replace(String folder, String name, Uint8List bytes) async {
    final part = '$name.part';
    final old = '$name.old';
    final found = await _folder.list(folder, {name, part, old});

    var hasCurrent = found.contains(name);
    if (found.contains(old)) {
      if (hasCurrent) {
        await _folder.delete(folder, old);
      } else {
        await _folder.rename(folder, old, name);
        hasCurrent = true;
      }
    }
    if (found.contains(part)) await _folder.delete(folder, part);

    await _folder.create(folder, part, bytes);
    try {
      if (hasCurrent) await _folder.rename(folder, name, old);
      await _folder.rename(folder, part, name);
    } catch (_) {
      // Also after the first of the two: a step that took too long counts as
      // failed but may still have been done. It cannot replace the new file,
      // because a rename never replaces one.
      if (hasCurrent) await _bestEffort(_folder.rename(folder, old, name));
      await _bestEffort(_folder.delete(folder, part));
      rethrow;
    }
    // The new file is in place; a leftover is removed by the next export.
    if (hasCurrent) await _bestEffort(_folder.delete(folder, old));
  }

  Future<void> _bestEffort(Future<void> step) async {
    try {
      await step;
    } catch (_) {
      // The failure that matters is the one already on its way up, or none.
    }
  }
}
