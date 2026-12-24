import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:opennutritracker/core/styles/dimens.dart';

enum HomeOverviewSlot { fasting, dashboard, quickLog }

/// The top of Home: the fasting chip, the dashboard and the quick-log row
/// with the water button.
///
/// The row goes under the dashboard, where a thumb reaches it, as long as all
/// of it fits in [reachableHeight]. Otherwise it stays above both, so that
/// nobody has to scroll to log water (#530).
///
/// A render object rather than a [Column], because the choice needs the
/// height of the dashboard, which depends on the language and the text size.
class HomeOverviewLayout
    extends SlottedMultiChildRenderObjectWidget<HomeOverviewSlot, RenderBox> {
  const HomeOverviewLayout({
    super.key,
    required this.reachableHeight,
    required this.fastingHeight,
    required this.fasting,
    required this.dashboard,
    required this.quickLog,
  });

  /// How much of Home shows without scrolling and is not under the + button.
  final double reachableHeight;

  /// The height to keep free for [fasting] while it is empty. The chip loads
  /// after the first frame, and the row must not change place when it does.
  final double fastingHeight;

  final Widget fasting;
  final Widget dashboard;
  final Widget quickLog;

  @override
  Iterable<HomeOverviewSlot> get slots => HomeOverviewSlot.values;

  @override
  Widget childForSlot(HomeOverviewSlot slot) => switch (slot) {
    HomeOverviewSlot.fasting => fasting,
    HomeOverviewSlot.dashboard => dashboard,
    HomeOverviewSlot.quickLog => quickLog,
  };

  @override
  SlottedContainerRenderObjectMixin<HomeOverviewSlot, RenderBox>
  createRenderObject(BuildContext context) =>
      RenderHomeOverview(reachableHeight, fastingHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHomeOverview renderObject,
  ) {
    renderObject
      ..reachableHeight = reachableHeight
      ..fastingHeight = fastingHeight;
  }
}

class RenderHomeOverview extends RenderBox
    with SlottedContainerRenderObjectMixin<HomeOverviewSlot, RenderBox> {
  RenderHomeOverview(this._reachableHeight, this._fastingHeight);

  double _reachableHeight;
  set reachableHeight(double value) {
    if (value == _reachableHeight) return;
    _reachableHeight = value;
    markNeedsLayout();
  }

  double _fastingHeight;
  set fastingHeight(double value) {
    if (value == _fastingHeight) return;
    _fastingHeight = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final heights = {
      for (final slot in HomeOverviewSlot.values)
        slot:
            (childForSlot(slot)!..layout(
                  BoxConstraints.tightFor(width: width),
                  parentUsesSize: true,
                ))
                .size
                .height,
    };
    final fasting = heights[HomeOverviewSlot.fasting]!;
    final dashboard = heights[HomeOverviewSlot.dashboard]!;
    final quickLog = heights[HomeOverviewSlot.quickLog]!;

    final fitsBelow =
        math.max(fasting, _fastingHeight) + dashboard + quickLog <=
        _reachableHeight;

    var y = 0.0;
    void place(HomeOverviewSlot slot) {
      (childForSlot(slot)!.parentData! as BoxParentData).offset = Offset(0, y);
      y += heights[slot]!;
    }

    if (fitsBelow) {
      HomeOverviewSlot.values.forEach(place);
    } else {
      y += Dimens.spacing8;
      place(HomeOverviewSlot.quickLog);
      place(HomeOverviewSlot.fasting);
      y += Dimens.spacing8;
      place(HomeOverviewSlot.dashboard);
    }
    size = constraints.constrain(Size(width, y));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      final data = child.parentData! as BoxParentData;
      context.paintChild(child, offset + data.offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      children.any((child) {
        final data = child.parentData! as BoxParentData;
        return result.addWithPaintOffset(
          offset: data.offset,
          position: position,
          hitTest: (result, transformed) =>
              child.hitTest(result, position: transformed),
        );
      });
}
