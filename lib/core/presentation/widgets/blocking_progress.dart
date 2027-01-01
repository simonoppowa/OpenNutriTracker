import 'dart:async';

import 'package:flutter/material.dart';

/// Runs [action] behind a progress indicator that nothing dismisses, for
/// work the user must neither walk away from nor start a second time.
///
/// Takes the navigator rather than a context: the screen that asked may be
/// gone by the end, and what follows [action] has to happen all the same.
Future<T> runBehindProgress<T>(
  NavigatorState navigator,
  Future<T> Function() action,
) async {
  final route = DialogRoute<void>(
    context: navigator.context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: Center(child: CircularProgressIndicator()),
    ),
  );
  unawaited(navigator.push(route));
  try {
    return await action();
  } finally {
    if (route.isActive) navigator.removeRoute(route);
  }
}
