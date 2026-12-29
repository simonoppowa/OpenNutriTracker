import 'package:logging/logging.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';

/// The picture in an open editor, before and during Save.
///
/// What is stored keeps pointing at the old picture until a save succeeds, so
/// that file is left alone until then. A picked picture waits beside it under
/// a name of its own, and goes again if the editor closes without saving it.
class UserImageEdit {
  UserImageEdit({
    required this.kind,
    required this.ownerId,
    required String? stored,
  }) : _stored = stored,
       _shown = stored;

  static final _log = Logger('UserImageEdit');

  final UserImageKind kind;
  final String ownerId;

  String? _stored;
  String? _shown;

  /// Pictures picked here that nothing stored uses.
  final _unused = <String>{};
  bool _saving = false;
  bool _closed = false;
  Future<void>? _importing;

  /// The picture to show in the editor, or null for none.
  String? get shown => _shown;

  /// Completes, never with an error, once no picked picture is being imported.
  /// Null when none is.
  Future<void>? get importing => _importing;

  Future<void> pick(String sourcePath) {
    final picking = _pick(sourcePath);
    final before = _importing;
    late final Future<void> importing;
    importing = () async {
      await before;
      try {
        await picking;
      } catch (_) {
        // Passed on to who picked it.
      }
      if (identical(_importing, importing)) _importing = null;
    }();
    _importing = importing;
    return picking;
  }

  Future<void> _pick(String sourcePath) async {
    final id = '$ownerId.${IdGenerator.getUniqueID()}';
    // Before the import, so that a half-written file goes as well.
    _unused.add(UserImageStorage.relativePathFor(kind, id));
    final picked = await UserImageStorage.importFrom(
      kind: kind,
      ownerId: id,
      sourcePath: sourcePath,
    );
    // A save that waits for this picture still stores it.
    if (_closed && !_saving) return _deleteUnused();
    _shown = picked;
  }

  void remove() => _shown = null;

  /// The path [save] stores, or null for no picture.
  ///
  /// With [keepStored], what had the old picture is not saved and still needs
  /// it, so a new picture keeps a file of its own.
  String? pathToSave({bool keepStored = false}) =>
      // Otherwise one name per owner: diary entries point at the same file and
      // follow a replaced picture.
      _unused.contains(_shown) && !(keepStored && _stored != null)
      ? UserImageStorage.relativePathFor(kind, ownerId)
      : _shown;

  /// Runs [store] with [pathToSave], once a picked picture is imported. The
  /// files follow only once it has succeeded; its error is passed on.
  Future<void> save(
    Future<void> Function(String? imagePath) store, {
    bool keepStored = false,
  }) async {
    _saving = true;
    try {
      if (_importing != null) await _importing;
      final shown = _shown;
      final path = pathToSave(keepStored: keepStored);
      await store(path);
      _unused.remove(shown);
      try {
        if (shown != null && path != null && path != shown) {
          await UserImageStorage.move(shown, path);
          await UserImage.photoChanged(path);
        } else if (path == null && _stored != null && !keepStored) {
          await UserImageStorage.delete(_stored!);
          await UserImage.photoChanged(_stored!);
        }
      } catch (e, st) {
        // The save itself went through, so it must not be reported as failed.
        _log.warning('Failed to update the picture after a save', e, st);
      }
      _stored = path;
      if (_shown == shown) _shown = path;
    } finally {
      _saving = false;
      if (_closed) await _deleteUnused();
    }
  }

  /// Call when the editor closes. A save that is still running finishes first.
  Future<void> close() async {
    _closed = true;
    if (!_saving) await _deleteUnused();
  }

  Future<void> _deleteUnused() async {
    for (final path in _unused.toList()) {
      try {
        await UserImageStorage.delete(path);
      } catch (e, st) {
        _log.warning('Failed to delete an unused picture', e, st);
      }
    }
  }
}
