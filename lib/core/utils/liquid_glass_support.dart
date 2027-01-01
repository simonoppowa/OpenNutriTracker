import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:logging/logging.dart';

/// Decides where the app draws Liquid Glass: on iOS 26 and later, the first
/// release whose own bars look that way. Android and older iOS keep the
/// Material bar (#1675).
class LiquidGlassSupport {
  LiquidGlassSupport._();

  static final _log = Logger('LiquidGlassSupport');

  static const int _firstIosMajorVersion = 26;

  /// Stands in for the iOS version in tests, which never run on iOS: `26` for
  /// a device that gets glass, `18` for one that does not. Reset it to null.
  @visibleForTesting
  static int? debugIosMajorVersion;

  static final int? _iosMajorVersion = !kIsWeb && Platform.isIOS
      ? parseMajorVersion(Platform.operatingSystemVersion)
      : null;

  static bool get isSupported =>
      (debugIosMajorVersion ?? _iosMajorVersion ?? 0) >= _firstIosMajorVersion;

  /// Whether to draw glass in [context]. Not with Increase Contrast on: the
  /// package then paints a grey, still translucent bar, on which the dark
  /// theme's labels measured 2.7:1 instead of 7.2:1. The Material bar is solid.
  static bool isEnabledOf(BuildContext context) =>
      isSupported && !MediaQuery.highContrastOf(context);

  /// The major version in [Platform.operatingSystemVersion], which on iOS
  /// reads like `Version 26.0.1 (Build 23A355)`. Null when there is none, so
  /// an unexpected format keeps the Material bar.
  @visibleForTesting
  static int? parseMajorVersion(String operatingSystemVersion) {
    final match = RegExp(r'\d+').firstMatch(operatingSystemVersion);
    return match == null ? null : int.tryParse(match[0]!);
  }

  /// Compiles the glass shaders before the first frame, where glass is used.
  ///
  /// Only a head start: each glass widget loads its shader itself when this
  /// did not run, so a failure is logged and never keeps the app from opening.
  static Future<void> initialize({
    @visibleForTesting Future<void> Function() warmUp = _warmUp,
  }) async {
    if (!isSupported) return;
    try {
      await warmUp();
    } catch (error, stackTrace) {
      _log.warning('Glass shader warm-up failed', error, stackTrace);
    }
  }

  // The package's monitor reports slow frames as Flutter errors. A debug
  // build is always slow, so only a profile build says anything useful.
  static Future<void> _warmUp() =>
      LiquidGlassWidgets.initialize(enablePerformanceMonitor: kProfileMode);
}
