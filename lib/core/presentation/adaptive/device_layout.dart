import 'dart:async';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';

/// The physical side of the window where iPhone Duo places its vertical
/// bar: the status bar, toolbar and tab bar, top to bottom.
enum VerticalBarSide { none, left, right }

/// A fold across the window, in logical pixels.
///
/// [active] is true while the device is partly folded and the fold divides
/// the screen into two usable regions; a flat-open device reports its fold
/// as inactive.
@immutable
class DeviceFold {
  final Rect bounds;
  final bool active;

  const DeviceFold({required this.bounds, required this.active});

  /// A fold running top to bottom, so the panes sit side by side.
  bool get isVertical => bounds.height > bounds.width;

  @override
  bool operator ==(Object other) =>
      other is DeviceFold && other.bounds == bounds && other.active == active;

  @override
  int get hashCode => Object.hash(bounds, active);
}

/// What the platform knows about the window that [MediaQuery] does not:
/// iPhone Duo's vertical bar side, its fold, and its status bar and camera.
///
/// Only iOS reports anything ([DeviceLayoutService]); everywhere else the
/// layout stays [DeviceLayout.compact], which is the app's phone layout.
@immutable
class DeviceLayout {
  final VerticalBarSide verticalBarSide;
  final List<DeviceFold> folds;

  /// Areas covered by the status bar and the front camera. On iPhone Duo
  /// these sit inside the vertical bar's strip, at its top or its bottom.
  final List<Rect> occlusions;

  const DeviceLayout({
    required this.verticalBarSide,
    required this.folds,
    this.occlusions = const [],
  });

  static const compact = DeviceLayout(
    verticalBarSide: VerticalBarSide.none,
    folds: [],
  );

  /// The fold that currently divides the window, if the device is partly
  /// folded.
  DeviceFold? get activeFold {
    for (final fold in folds) {
      if (fold.active) return fold;
    }
    return null;
  }

  /// The fold's position whether or not the device is folded right now.
  DeviceFold? get anyFold => folds.isEmpty ? null : folds.first;

  /// The same layout in the coordinates of a box whose top-left corner sits
  /// at [origin] in the window.
  DeviceLayout shifted(Offset origin) => DeviceLayout(
    verticalBarSide: verticalBarSide,
    folds: [
      for (final fold in folds)
        DeviceFold(bounds: fold.bounds.shift(-origin), active: fold.active),
    ],
    occlusions: [for (final rect in occlusions) rect.shift(-origin)],
  );

  factory DeviceLayout.fromMap(Map<Object?, Object?> map) {
    Rect rectOf(Map<Object?, Object?> region) {
      double read(String key) => (region[key] as num).toDouble();
      return Rect.fromLTWH(
        read('left'),
        read('top'),
        read('width'),
        read('height'),
      );
    }

    List<Map<Object?, Object?>> regions(String key) => [
      for (final raw in (map[key] as List<Object?>? ?? const []))
        raw as Map<Object?, Object?>,
    ];

    return DeviceLayout(
      verticalBarSide: switch (map['verticalBarSide']) {
        'left' => VerticalBarSide.left,
        'right' => VerticalBarSide.right,
        _ => VerticalBarSide.none,
      },
      folds: [
        for (final fold in regions('folds'))
          DeviceFold(bounds: rectOf(fold), active: fold['active'] == true),
      ],
      occlusions: [for (final region in regions('occlusions')) rectOf(region)],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DeviceLayout &&
      other.verticalBarSide == verticalBarSide &&
      listEquals(other.folds, folds) &&
      listEquals(other.occlusions, occlusions);

  @override
  int get hashCode => Object.hash(
    verticalBarSide,
    Object.hashAll(folds),
    Object.hashAll(occlusions),
  );

  @override
  String toString() =>
      'DeviceLayout(bar: $verticalBarSide, '
      'folds: ${folds.map((f) => '${f.bounds} active=${f.active}')})';
}

/// Listens to `com.opennutritracker/device_layout`, which
/// `ios/Runner/DeviceLayoutChannel.m` drives.
class DeviceLayoutService extends ValueNotifier<DeviceLayout> {
  static const _channel = MethodChannel('com.opennutritracker/device_layout');
  static final _log = Logger('DeviceLayoutService');

  final bool _listening;
  bool _disposed = false;

  DeviceLayoutService()
    : _listening = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS,
      super(DeviceLayout.compact) {
    if (!_listening) return;
    _channel.setMethodCallHandler(_onCall);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final map = await _channel.invokeMapMethod<Object?, Object?>('get');
      if (map != null && !_disposed) value = DeviceLayout.fromMap(map);
    } on MissingPluginException {
      // Not attached, e.g. under a test or a host without the Runner code.
    } on PlatformException catch (e) {
      _log.warning('Could not read the device layout: $e');
    }
  }

  Future<void> _onCall(MethodCall call) async {
    if (call.method == 'changed' && call.arguments is Map) {
      value = DeviceLayout.fromMap(call.arguments as Map<Object?, Object?>);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (_listening) _channel.setMethodCallHandler(null);
    super.dispose();
  }
}

/// Makes the current [DeviceLayout] available below it.
///
/// While a fold divides the screen side by side, it is also reported
/// through [MediaQueryData.displayFeatures], so Flutter's dialogs, sheets
/// and menus open on one side of it the way UIKit's do. A fold across the
/// middle (the device standing like a laptop) is left out: Flutter would put
/// bottom sheets in the top half.
class DeviceLayoutScope extends StatelessWidget {
  final ValueListenable<DeviceLayout> layout;
  final Widget child;

  const DeviceLayoutScope({
    super.key,
    required this.layout,
    required this.child,
  });

  /// The nearest layout, or [DeviceLayout.compact] when there is none.
  static DeviceLayout of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DeviceLayoutData>()?.layout ??
      DeviceLayout.compact;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DeviceLayout>(
      valueListenable: layout,
      builder: (context, value, child) {
        // The fold the layout splits around, flat or folded, so dialogs,
        // sheets and menus open on one side of it like the content, and
        // don't jump across as the device folds.
        final fold = value.anyFold;
        final mediaQuery = MediaQuery.of(context);
        // Always a MediaQuery, so the app below isn't remounted when the
        // fold starts or stops being reported.
        return MediaQuery(
          data: fold == null || !fold.isVertical
              ? mediaQuery
              : mediaQuery.copyWith(
                  displayFeatures: [
                    ...mediaQuery.displayFeatures,
                    DisplayFeature(
                      bounds: fold.bounds,
                      type: DisplayFeatureType.fold,
                      state: fold.active
                          ? DisplayFeatureState.postureHalfOpened
                          : DisplayFeatureState.postureFlat,
                    ),
                  ],
                ),
          child: DeviceLayoutData(layout: value, child: child!),
        );
      },
      child: child,
    );
  }
}

/// Provides [layout] to [DeviceLayoutScope.of] below it. Used directly to
/// hand a subtree the layout in its own coordinates
/// (see [DeviceLayout.shifted]).
class DeviceLayoutData extends InheritedWidget {
  final DeviceLayout layout;

  const DeviceLayoutData({
    super.key,
    required this.layout,
    required super.child,
  });

  @override
  bool updateShouldNotify(DeviceLayoutData oldWidget) =>
      oldWidget.layout != layout;
}
