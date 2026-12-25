import 'dart:io';

import 'package:flutter/material.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';

/// A photo the user attached to a recipe or a custom meal, read from the
/// app's documents directory, with [fallback] in its place while the path
/// resolves and whenever the photo can't be shown: the file was deleted,
/// the stored value is not a user-image slug, or the bytes don't decode.
///
/// [storedPath] is the value as persisted (`recipe_images/<id>.webp`); see
/// [UserImageStorage.existingFile] for how it is resolved.
class UserImage extends StatefulWidget {
  final String storedPath;
  final Widget fallback;
  final double? width;
  final double? height;
  final BoxFit fit;

  /// Decodes a small copy of the photo, for a list row. Photos are stored at
  /// 1024 px on the short edge, about 5 MB each once decoded, and a list
  /// holds many.
  final bool thumbnail;

  const UserImage({
    super.key,
    required this.storedPath,
    required this.fallback,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.thumbnail = false,
  });

  /// Goes up when [photoChanged] reports a photo written or removed.
  static final _revision = ValueNotifier<int>(0);

  /// Shows the new state of the photo at [relativePath] everywhere it is on
  /// screen. A photo keeps its path when it is replaced, so without this the
  /// old picture stays, in the image cache and in the widgets showing it.
  static Future<void> photoChanged(String relativePath) async {
    final photo = FileImage(
      File(await UserImageStorage.absolutePath(relativePath)),
    );
    await photo.evict();
    await _thumbnailOf(photo).evict();
    _revision.value++;
  }

  /// One size for every row, so [photoChanged] knows what to evict. It fills
  /// a 56 px slot on a 4x screen from a 16:9 photo.
  static ImageProvider _thumbnailOf(FileImage photo) => ResizeImage(
    photo,
    width: 400,
    height: 400,
    policy: ResizeImagePolicy.fit,
  );

  @override
  State<UserImage> createState() => _UserImageState();
}

class _UserImageState extends State<UserImage> {
  late Future<File?> _file;

  @override
  void initState() {
    super.initState();
    _file = UserImageStorage.existingFile(widget.storedPath);
    UserImage._revision.addListener(_onPhotoChanged);
  }

  @override
  void dispose() {
    UserImage._revision.removeListener(_onPhotoChanged);
    super.dispose();
  }

  void _onPhotoChanged() => setState(() {
    _file = UserImageStorage.existingFile(widget.storedPath);
  });

  @override
  void didUpdateWidget(UserImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storedPath != widget.storedPath) {
      _file = UserImageStorage.existingFile(widget.storedPath);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      // A new key drops the picture on show, which an equal path would keep.
      key: ValueKey(UserImage._revision.value),
      future: _file,
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file == null) return widget.fallback;
        final photo = FileImage(file);
        return Image(
          image: widget.thumbnail ? UserImage._thumbnailOf(photo) : photo,
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          // The name stands beside every photo. Unlabelled, the picture would
          // only make a screen reader call the whole row an image.
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => widget.fallback,
        );
      },
    );
  }
}
