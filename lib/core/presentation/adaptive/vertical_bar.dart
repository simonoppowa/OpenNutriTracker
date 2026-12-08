import 'dart:math' as math;
import 'dart:ui' show DisplayFeature;

import 'package:flutter/material.dart';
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

/// Lays [child] out beside the vertical bar strip, if there is one, and
/// paints the strip with the page's background.
///
/// Flutter's scaffolds keep app bars clear of a side inset but not their
/// bodies, so without this a pushed screen's content would run under the
/// status bar on iPhone Duo.
class VerticalBarSafeArea extends StatelessWidget {
  final Widget child;

  const VerticalBarSafeArea({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final layout = DeviceLayoutScope.of(context);
    final mediaQuery = MediaQuery.of(context);
    final bar = VerticalBarGeometry.resolve(layout, mediaQuery);
    if (bar == null) return child;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Padding(
        padding: bar.side == VerticalBarSide.left
            ? EdgeInsets.only(left: bar.width)
            : EdgeInsets.only(right: bar.width),
        child: DeviceLayoutData(
          layout: layout.shifted(bar.contentOrigin),
          child: MediaQuery(
            data: bar.contentMediaQuery(mediaQuery),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Wraps every pushed page in [VerticalBarSafeArea], except the ones named
/// in [ownsBar], which draw into the strip themselves.
class VerticalBarPageTransitionsBuilder extends PageTransitionsBuilder {
  final PageTransitionsBuilder inner;
  final Set<String> ownsBar;

  const VerticalBarPageTransitionsBuilder({
    required this.inner,
    this.ownsBar = const {},
  });

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      inner.delegatedTransition;

  @override
  Duration get transitionDuration => inner.transitionDuration;

  @override
  Duration get reverseTransitionDuration => inner.reverseTransitionDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final page = ownsBar.contains(route.settings.name)
        ? child
        : VerticalBarSafeArea(child: child);
    return inner.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      page,
    );
  }
}

/// Puts [child] beside the vertical bar strip and builds the strip's
/// content with [stripBuilder]; without a strip, [child] fills the window.
///
/// The tree keeps the same shape either way, so [child]'s state survives
/// the strip coming and going, e.g. when the open device turns from portrait
/// to the book pose.
class VerticalBarShell extends StatelessWidget {
  final Widget Function(BuildContext context, VerticalBarGeometry bar)
  stripBuilder;
  final Color stripColor;
  final Widget child;

  const VerticalBarShell({
    super.key,
    required this.stripBuilder,
    required this.stripColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final layout = DeviceLayoutScope.of(context);
    final mediaQuery = MediaQuery.of(context);
    final bar = VerticalBarGeometry.resolve(layout, mediaQuery);
    final content = Expanded(
      key: const ValueKey('content'),
      child: DeviceLayoutData(
        layout: bar == null ? layout : layout.shifted(bar.contentOrigin),
        child: MediaQuery(
          data: bar == null ? mediaQuery : bar.contentMediaQuery(mediaQuery),
          child: child,
        ),
      ),
    );
    final strip = bar == null
        ? null
        : Material(
            key: const ValueKey('strip'),
            color: stripColor,
            child: SizedBox(
              width: bar.width,
              child: stripBuilder(context, bar),
            ),
          );
    return ColoredBox(
      color: stripColor,
      child: Row(
        // The strip sits on a physical side, whatever the text direction.
        textDirection: TextDirection.ltr,
        children: [
          if (strip != null && bar!.side == VerticalBarSide.left) strip,
          content,
          if (strip != null && bar!.side == VerticalBarSide.right) strip,
        ],
      ),
    );
  }
}
