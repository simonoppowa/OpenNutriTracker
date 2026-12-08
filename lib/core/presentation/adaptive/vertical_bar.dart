import 'dart:math' as math;
import 'dart:ui' show DisplayFeature;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';

/// Where iPhone Duo's vertical bar strip is, and which part of it is free.
///
/// On the outer display, and on the inner one held like a book, iOS moves
/// the status bar to one side and reserves a strip of safe area there for
/// the app's toolbar and tab bar. The status bar and the front camera take
/// one end of the strip; [freeTop] and [freeBottom] bound what is left.
@immutable
class VerticalBarGeometry {
  final VerticalBarSide side;

  /// The strip's width, taken from the safe area on [side].
  final double width;

  /// Distance from the window's top to the free part of the strip.
  final double freeTop;

  /// Distance from the window's bottom to the free part of the strip.
  final double freeBottom;

  const VerticalBarGeometry({
    required this.side,
    required this.width,
    required this.freeTop,
    required this.freeBottom,
  });

  /// The strip for [layout] in a window described by [mediaQuery], or null
  /// when there is none.
  ///
  /// The width comes from [MediaQueryData.viewPadding] rather than from
  /// [layout], so a layout message that arrives a frame after a rotation
  /// can't open a strip the window doesn't have.
  static VerticalBarGeometry? resolve(
    DeviceLayout layout,
    MediaQueryData mediaQuery,
  ) {
    final side = layout.verticalBarSide;
    final padding = mediaQuery.viewPadding;
    final width = switch (side) {
      VerticalBarSide.left => padding.left,
      VerticalBarSide.right => padding.right,
      VerticalBarSide.none => 0.0,
    };
    if (width <= 0) return null;

    final size = mediaQuery.size;
    final strip = side == VerticalBarSide.left
        ? Rect.fromLTWH(0, 0, width, size.height)
        : Rect.fromLTWH(size.width - width, 0, width, size.height);
    var freeTop = padding.top;
    var freeBottom = padding.bottom;
    for (final occlusion in layout.occlusions) {
      if (!occlusion.overlaps(strip)) continue;
      if (occlusion.center.dy < size.height / 2) {
        freeTop = math.max(freeTop, occlusion.bottom);
      } else {
        freeBottom = math.max(freeBottom, size.height - occlusion.top);
      }
    }
    return VerticalBarGeometry(
      side: side,
      width: width,
      freeTop: freeTop,
      freeBottom: freeBottom,
    );
  }

  /// Where the window's origin lands once the strip is taken off it.
  Offset get contentOrigin =>
      side == VerticalBarSide.left ? Offset(width, 0) : Offset.zero;

  /// [mediaQuery] for the part of the window beside the strip: narrower, with
  /// no safe area left on the strip's side.
  MediaQueryData contentMediaQuery(MediaQueryData mediaQuery) {
    EdgeInsets trim(EdgeInsets insets) => side == VerticalBarSide.left
        ? insets.copyWith(left: 0)
        : insets.copyWith(right: 0);
    final dx = contentOrigin.dx;
    return mediaQuery.copyWith(
      size: Size(mediaQuery.size.width - width, mediaQuery.size.height),
      padding: trim(mediaQuery.padding),
      viewPadding: trim(mediaQuery.viewPadding),
      displayFeatures: [
        for (final feature in mediaQuery.displayFeatures)
          DisplayFeature(
            bounds: feature.bounds.translate(-dx, 0),
            type: feature.type,
            state: feature.state,
          ),
      ],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is VerticalBarGeometry &&
      other.side == side &&
      other.width == width &&
      other.freeTop == freeTop &&
      other.freeBottom == freeBottom;

  @override
  int get hashCode => Object.hash(side, width, freeTop, freeBottom);
}

/// Lays the app's Navigator out beside iPhone Duo's vertical bar strip, and
/// lets pages put their toolbar into the strip with [VerticalToolbar].
///
/// It sits above the Navigator, so every route, dialog, sheet, menu and
/// snack bar stays clear of the strip without changes at the call sites.
/// The tree has the same shape with and without a strip, so the Navigator
/// and its pages keep their state when the device turns or opens.
///
/// Used on iOS only (see `main.dart`); elsewhere there is no strip and no
/// [VerticalBarScope], and [VerticalToolbar] builds nothing.
class VerticalBarHost extends StatefulWidget {
  final VerticalBarRoutes routes;
  final Widget child;

  const VerticalBarHost({super.key, required this.routes, required this.child});

  @override
  State<VerticalBarHost> createState() => _VerticalBarHostState();
}

class _VerticalBarHostState extends State<VerticalBarHost> {
  late final OverlayEntry _entry = OverlayEntry(builder: _buildContent);

  // Above the pages and their toolbars (which the root overlay paints just
  // above [_entry]): dims the strip while a dialog, sheet or menu is open,
  // whether or not the page below has a toolbar.
  late final OverlayEntry _barrier = OverlayEntry(builder: _buildBarrier);

  @override
  void didUpdateWidget(VerticalBarHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The entry's builder reads widget.child, which it can't depend on.
    _entry.markNeedsBuild();
  }

  @override
  void dispose() {
    for (final entry in [_entry, _barrier]) {
      entry.remove();
      entry.dispose();
    }
    super.dispose();
  }

  Widget _buildBarrier(BuildContext context) {
    final scope = VerticalBarScope.maybeOf(context);
    final bar = scope?.geometry;
    if (scope == null || bar == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: scope.routes,
      builder: (context, _) {
        final popups = scope.routes.popups;
        if (popups.isEmpty) return const SizedBox.shrink();
        return Positioned(
          left: bar.side == VerticalBarSide.left ? 0 : null,
          right: bar.side == VerticalBarSide.right ? 0 : null,
          top: 0,
          bottom: 0,
          width: bar.width,
          child: _StripBarrier(popups: popups),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context) {
    final bar = VerticalBarScope.geometryOf(context);
    final layout = DeviceLayoutScope.of(context);
    final mediaQuery = MediaQuery.of(context);
    final left = bar?.side == VerticalBarSide.left ? bar!.width : 0.0;
    final right = bar?.side == VerticalBarSide.right ? bar!.width : 0.0;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Row(
        // The strip sits on a physical side, whatever the text direction.
        textDirection: TextDirection.ltr,
        children: [
          SizedBox(width: left),
          Expanded(
            child: DeviceLayoutData(
              layout: bar == null ? layout : layout.shifted(bar.contentOrigin),
              child: MediaQuery(
                data: bar == null
                    ? mediaQuery
                    : bar.contentMediaQuery(mediaQuery),
                child: widget.child,
              ),
            ),
          ),
          SizedBox(width: right),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bar = VerticalBarGeometry.resolve(
      DeviceLayoutScope.of(context),
      MediaQuery.of(context),
    );
    return VerticalBarScope(
      geometry: bar,
      routes: widget.routes,
      child: Overlay(initialEntries: [_entry, _barrier]),
    );
  }
}

/// The strip's geometry, in window coordinates, for everything below
/// [VerticalBarHost], including pages, whose own [MediaQuery] no longer shows
/// the strip.
class VerticalBarScope extends InheritedWidget {
  final VerticalBarGeometry? geometry;
  final VerticalBarRoutes routes;

  const VerticalBarScope({
    super.key,
    required this.geometry,
    required this.routes,
    required super.child,
  });

  static VerticalBarScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<VerticalBarScope>();

  /// The strip, or null when there is none (or no host).
  static VerticalBarGeometry? geometryOf(BuildContext context) =>
      maybeOf(context)?.geometry;

  @override
  bool updateShouldNotify(VerticalBarScope oldWidget) =>
      oldWidget.geometry != geometry || oldWidget.routes != routes;
}

/// Follows the Navigator's routes, so the strip shows the toolbar of the
/// page on top and goes inert while a dialog, sheet or menu covers it.
class VerticalBarRoutes extends NavigatorObserver with ChangeNotifier {
  final _routes = <Route<dynamic>>[];
  final _closing = <ModalRoute<dynamic>>[];

  /// The topmost page, whose toolbar the strip shows.
  PageRoute<dynamic>? get topPage {
    for (final route in _routes.reversed) {
      if (route is PageRoute) return route;
    }
    return null;
  }

  /// Dialogs, sheets and menus above [topPage], including ones still
  /// animating away, bottom first.
  List<ModalRoute<dynamic>> get popups {
    final open = <ModalRoute<dynamic>>[];
    for (final route in _routes.reversed) {
      if (route is PageRoute) break;
      if (route is ModalRoute) open.insert(0, route);
    }
    return [..._closing, ...open];
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    _changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    if (route is ModalRoute && route is! PageRoute) _closeLater(route);
    _changed();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _changed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (newRoute != null) {
      if (index < 0) {
        _routes.add(newRoute);
      } else {
        _routes[index] = newRoute;
      }
    } else if (index >= 0) {
      _routes.removeAt(index);
    }
    _changed();
  }

  // A popped popup keeps the strip inert, and tinted, until its exit
  // animation ends, as its own barrier does over the page.
  void _closeLater(ModalRoute<dynamic> route) {
    final animation = route.animation;
    if (animation == null || animation.isDismissed) return;
    _closing.add(route);
    void onStatus(AnimationStatus status) {
      if (!status.isDismissed) return;
      animation.removeStatusListener(onStatus);
      _closing.remove(route);
      _changed();
    }

    animation.addStatusListener(onStatus);
  }

  // The first route arrives while the Navigator builds; listeners can't
  // rebuild then.
  void _changed() {
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) => notifyListeners());
    } else {
      notifyListeners();
    }
  }
}

/// A page's controls in iPhone Duo's vertical bar strip: [top] from the top
/// of the strip's free part down (Back or Close first, then actions, as the
/// HIG orders them), [bottom] from its bottom up (a tab bar).
///
/// Takes no space where it is placed; [child], if any, is built there. Shown
/// only while there is a strip and this page is the top one. Items should be
/// icon buttons with tooltips: the strip sizes them, and the tooltip is the
/// label VoiceOver reads.
class VerticalToolbar extends StatefulWidget {
  final List<Widget> top;
  final List<Widget> bottom;

  /// The strip's background; the page's canvas by default.
  final Color? stripColor;

  /// The buttons' colour; by default the theme's, or, on a [stripColor] of
  /// the other brightness, white or black.
  final Color? foregroundColor;
  final Widget? child;

  /// Button sizes: comfortable, and the smallest. The closed device held in
  /// landscape leaves 232 pt, which fits five 44 pt buttons.
  static const roomyExtent = 48.0;
  static const tightExtent = 44.0;
  static const gap = 8.0;

  const VerticalToolbar({
    super.key,
    this.top = const [],
    this.bottom = const [],
    this.stripColor,
    this.foregroundColor,
    this.child,
  });

  @override
  State<VerticalToolbar> createState() => _VerticalToolbarState();
}

class _VerticalToolbarState extends State<VerticalToolbar> {
  final _portal = OverlayPortalController();

  // Its own Overlay, so tooltips of the strip's buttons have one above them
  // (the Navigator's isn't).
  late final OverlayEntry _entry = OverlayEntry(builder: _buildStrip);
  bool _inserted = false;

  @override
  void initState() {
    super.initState();
    _portal.show();
  }

  @override
  void didUpdateWidget(VerticalToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _entry.markNeedsBuild();
  }

  @override
  void dispose() {
    if (_inserted) _entry.remove();
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child ?? const SizedBox.shrink();
    if (VerticalBarScope.maybeOf(context) == null ||
        ModalRoute.of(context) is! PageRoute) {
      return child;
    }
    return OverlayPortal(
      controller: _portal,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: (_) {
        _inserted = true;
        return Positioned.fill(
          child: Overlay(clipBehavior: Clip.none, initialEntries: [_entry]),
        );
      },
      child: child,
    );
  }

  // A transparent bar (e.g. over an image) leaves the strip the canvas.
  Color? get _stripColor {
    final color = widget.stripColor;
    return color == null || color.a == 0 ? null : color;
  }

  Color? _foreground(BuildContext context) {
    final strip = _stripColor;
    if (widget.foregroundColor != null || strip == null) {
      return widget.foregroundColor;
    }
    final brightness = ThemeData.estimateBrightnessForColor(strip);
    if (brightness == Theme.of(context).brightness) return null;
    return brightness == Brightness.dark ? Colors.white : Colors.black;
  }

  Widget _buildStrip(BuildContext context) {
    final scope = VerticalBarScope.maybeOf(context);
    final bar = scope?.geometry;
    final route = ModalRoute.of(context);
    if (scope == null || bar == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: scope.routes,
      builder: (context, _) {
        if (scope.routes.topPage != route) return const SizedBox.shrink();
        final popups = scope.routes.popups;
        Widget strip(Widget child) => Positioned(
          left: bar.side == VerticalBarSide.left ? 0 : null,
          right: bar.side == VerticalBarSide.right ? 0 : null,
          top: 0,
          bottom: 0,
          width: bar.width,
          child: child,
        );
        return Stack(
          children: [
            strip(
              ColoredBox(
                color: _stripColor ?? Theme.of(context).scaffoldBackgroundColor,
                child: Padding(
                  padding: EdgeInsets.only(
                    top: bar.freeTop,
                    bottom: bar.freeBottom,
                  ),
                  child: IgnorePointer(
                    ignoring: popups.isNotEmpty,
                    child: ExcludeSemantics(
                      excluding: popups.isNotEmpty,
                      child: Material(
                        type: MaterialType.transparency,
                        child: _StripItems(
                          top: widget.top,
                          bottom: widget.bottom,
                          foregroundColor: _foreground(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StripItems extends StatelessWidget {
  final List<Widget> top;
  final List<Widget> bottom;
  final Color? foregroundColor;

  const _StripItems({
    required this.top,
    required this.bottom,
    this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = VerticalToolbar.gap;
        final free = constraints.maxHeight;
        final count = top.length + bottom.length;
        final roomy = free >= count * VerticalToolbar.roomyExtent + 3 * gap;
        final extent = roomy
            ? VerticalToolbar.roomyExtent
            : VerticalToolbar.tightExtent;
        final padding = roomy ? gap : 0.0;
        assert(
          free <= 0 || count * extent <= free,
          'The vertical bar strip has room for ${free ~/ extent} buttons, '
          'not $count.',
        );
        final height = math.max(free - 2 * padding, count * extent);
        // Scaled down, the column is still as wide as the strip.
        final scale = free > 0 ? (free - 2 * padding) / height : 1.0;
        Widget item(Widget child) => _StripHitArea(child: child);
        return IconButtonTheme(
          data: IconButtonThemeData(
            style: ButtonStyle(
              fixedSize: WidgetStatePropertyAll(Size.square(extent)),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: foregroundColor == null
                  ? null
                  : WidgetStatePropertyAll(foregroundColor),
            ),
          ),
          // A long press is a press, as on iOS, not a tooltip; the tooltip
          // stays the button's VoiceOver label.
          child: TooltipTheme(
            data: TooltipTheme.of(
              context,
            ).copyWith(triggerMode: TooltipTriggerMode.manual),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: padding),
              // Last resort for a strip shorter than any measured pose.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: constraints.maxWidth / scale,
                  height: height,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ...top.map(item),
                      const Spacer(),
                      ...bottom.map(item),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Centres a strip button in a row as wide as the strip, and gives it the
/// whole row: a touch beside the button lands on it, so the strip has no dead
/// bands either side of its buttons.
class _StripHitArea extends SingleChildRenderObjectWidget {
  const _StripHitArea({required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderStripHitArea(textDirection: Directionality.maybeOf(context));

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderStripHitArea renderObject,
  ) {
    renderObject.textDirection = Directionality.maybeOf(context);
  }
}

class _RenderStripHitArea extends RenderPositionedBox {
  _RenderStripHitArea({super.textDirection});

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null || !child.hasSize || child.size.isEmpty) return false;
    final offset = (child.parentData! as BoxParentData).offset;
    // Strictly inside the child, which tests a half-open rectangle.
    const inset = 0.5;
    final inside = Offset(
      (position.dx - offset.dx).clamp(inset, child.size.width - inset),
      (position.dy - offset.dy).clamp(inset, child.size.height - inset),
    );
    return result.addWithPaintOffset(
      offset: offset,
      position: inside + offset,
      hitTest: (result, transformed) =>
          child.hitTest(result, position: transformed),
    );
  }
}

/// Over the strip while dialogs, sheets or menus are open: their barrier
/// colour, faded with them, and a tap that dismisses the top one when its
/// own barrier would.
class _StripBarrier extends StatelessWidget {
  final List<ModalRoute<dynamic>> popups;

  const _StripBarrier({required this.popups});

  @override
  Widget build(BuildContext context) {
    final top = popups.last;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: top.barrierDismissible && top.isCurrent
          ? () => top.navigator?.maybePop()
          : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final popup in popups)
            if (popup.barrierColor case final color?
                when color.a > 0 && popup.animation != null)
              AnimatedBuilder(
                animation: popup.animation!,
                builder: (context, _) => ColoredBox(
                  color: color.withValues(
                    alpha: color.a * popup.animation!.value.clamp(0.0, 1.0),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
