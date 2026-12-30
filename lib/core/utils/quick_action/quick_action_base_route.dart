import 'dart:async';

import 'package:flutter/material.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';

/// An invisible floor under a screen that a widget button opened on top of
/// another one (#832).
///
/// Logging a food ends in "unwind to the main screen", which would also
/// remove a form that was open before the tap, with whatever is typed in it.
/// This route carries the main screen's name, and `namedRouteOrFirst` stops
/// at it for every other name, so those unwinds end here. It then removes
/// itself and shows the form again.
class QuickActionBaseRoute extends PageRouteBuilder<void> {
  QuickActionBaseRoute()
    : super(
        settings: const RouteSettings(name: NavigationOptions.mainRoute),
        opaque: false,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      );

  static int _open = 0;

  /// Whether a screen opened from a widget button lies over another one.
  static bool get isOpen => _open > 0;

  @override
  void install() {
    super.install();
    _open++;
  }

  @override
  void dispose() {
    _open--;
    super.dispose();
  }

  @override
  void didPopNext(Route<dynamic> nextRoute) {
    super.didPopNext(nextRoute);
    // The navigator is still busy with the pop that led here. By the time
    // this runs, the same code may have pushed its next screen.
    scheduleMicrotask(() {
      if (isCurrent) navigator?.pop();
    });
  }
}
