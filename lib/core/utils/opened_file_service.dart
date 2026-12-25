import 'dart:io';

import 'package:flutter/services.dart';

/// Why a file another app opened with this one cannot be used.
enum OpenedFileProblem { unreadable, tooLarge }

/// A file another app opened with this one (#621). Nothing about it is
/// trusted: [name] is only for showing, and [path] is a private copy under a
/// name of our own.
class OpenedFile {
  final String? name;

  /// Null when there is a [problem].
  final String? path;

  /// Of the contents. The address would not do: an app can write a new
  /// version of a file to the same one.
  final String? digest;
  final OpenedFileProblem? problem;

  const OpenedFile({this.name, this.path, this.digest, this.problem});

  /// Whether [other] would show the user the same thing again.
  bool isRepeatedBy(OpenedFile other) => problem != null
      ? problem == other.problem
      : digest != null && digest == other.digest;

  /// Deletes the private copy. Safe to call twice.
  void delete() {
    final path = this.path;
    if (path == null) return;
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // Already gone, or Android cleared the cache. What is left is deleted
      // on the next start.
    }
  }
}

/// Hands over the files that "Open with" delivered to `OpenedFileInbox`.
///
/// Only Android registers the other end, so everywhere else there is never a
/// file waiting.
class OpenedFileService {
  static const _channel = MethodChannel('com.opennutritracker/opened_file');

  static VoidCallback? _listener;

  /// Calls [onArrived] when a file becomes ready while the app is running.
  /// One that arrived earlier is not announced again: call [take] first.
  static void listen(VoidCallback onArrived) {
    _listener = onArrived;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openedFileArrived') _listener?.call();
    });
  }

  /// Ends [listen], unless someone else is listening by now: a new main
  /// screen starts before the one it replaces is disposed.
  static void stopListening(VoidCallback onArrived) {
    if (_listener == onArrived) _listener = null;
  }

  /// The waiting file, or null. Each file is handed over once.
  static Future<OpenedFile?> take() async {
    final Map<String, String?>? file;
    try {
      file = await _channel.invokeMapMethod<String, String?>('takeOpenedFile');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
    if (file == null) return null;
    final path = file['path'];
    return OpenedFile(
      name: file['name'],
      path: path,
      digest: file['digest'],
      problem: switch (file['problem']) {
        'too_large' => OpenedFileProblem.tooLarge,
        null when path != null => null,
        _ => OpenedFileProblem.unreadable,
      },
    );
  }
}
