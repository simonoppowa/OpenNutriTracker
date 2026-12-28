import 'dart:async';

import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

final _log = Logger('EntryChange');

/// The message about a change that failed, while it is shown.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _failure;

/// Runs [change], which edits or deletes a logged entry, and returns whether
/// it went through. If it did not, the user is told here, so the caller only
/// reports the success and reloads.
Future<bool> tryEntryChange(
  BuildContext context,
  Future<void> Function() change,
) async {
  // Looked up first: a reload during the write can take [context] away.
  final messenger = ScaffoldMessenger.of(context);
  final s = S.of(context);
  // Tried again: the message about the last try is out of date.
  if (_failure != null) messenger.removeCurrentSnackBar();
  try {
    await change();
    return true;
  } catch (error, stackTrace) {
    _log.severe('Changing a logged entry failed', error, stackTrace);
    // Caught here, it no longer reaches crash reports on its own.
    Sentry.captureException(error, stackTrace: stackTrace);
    messenger.removeCurrentSnackBar();
    final failure = messenger.showSnackBar(
      SnackBar(content: Text(s.customMealsChangeFailedSnackbar)),
    );
    _failure = failure;
    unawaited(
      failure.closed.whenComplete(() {
        if (identical(_failure, failure)) _failure = null;
      }),
    );
    return false;
  }
}
