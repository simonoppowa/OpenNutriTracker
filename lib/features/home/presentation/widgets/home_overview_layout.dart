import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/home/presentation/widgets/fasting_home_chip.dart';

/// Tells the [HomeOverviewLayout] in [child] how high Home is.
///
/// Only that layout depends on the height. Home itself must not be built again
/// for a new one: it asks for the disclaimer on each build.
class HomeViewport extends StatefulWidget {
  const HomeViewport({super.key, required this.child});

  final Widget child;

  /// How much of Home shows without scrolling and is not under the + button.
  static double _reachableHeightOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ReachableHeight>()!.height;

  @override
  State<HomeViewport> createState() => _HomeViewportState();
}

class _HomeViewportState extends State<HomeViewport>
    with WidgetsBindingObserver {
  bool _isKeyboardOpen = false;

  /// The height of Home when no keyboard was over it, so that the water button
  /// does not change place while someone types.
  double _fullHeight = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isKeyboardOpen = View.of(context).viewInsets.bottom > 0;
  }

  @override
  void didChangeMetrics() {
    final isOpen = View.of(context).viewInsets.bottom > 0;
    if (isOpen != _isKeyboardOpen) setState(() => _isKeyboardOpen = isOpen);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!_isKeyboardOpen) _fullHeight = constraints.maxHeight;
        return _ReachableHeight(
          height: _fullHeight - Dimens.addButtonSize / 2,
          child: widget.child,
        );
      },
    );
  }
}

class _ReachableHeight extends InheritedWidget {
  const _ReachableHeight({required this.height, required super.child});

  final double height;

  @override
  bool updateShouldNotify(_ReachableHeight oldWidget) =>
      height != oldWidget.height;
}

enum HomeOverviewSlot { fasting, dashboard, quickLog, hint }

/// The top of Home: the fasting chip, the dashboard, the quick-log row with
/// the water button, and the hint under that row while nothing is logged.
///
/// The row goes under the dashboard, where a thumb reaches it, as long as all
/// of it shows without scrolling there. Otherwise it stays above both, so that
/// nobody has to scroll to log water (#530). The hint does not count, so that
/// the row stays in its place when the first food is logged. Needs a
/// [HomeViewport] above it.
///
/// A render object rather than a [Column], because the choice needs the
/// height of the dashboard, which depends on the language and the text size.
class HomeOverviewLayout
    extends SlottedMultiChildRenderObjectWidget<HomeOverviewSlot, RenderBox> {
  const HomeOverviewLayout({
    super.key,
    required this.fasting,
    required this.dashboard,
    required this.quickLog,
    required this.hint,
  });

  final Widget fasting;
  final Widget dashboard;
  final Widget quickLog;
  final Widget hint;

  @override
  Iterable<HomeOverviewSlot> get slots => HomeOverviewSlot.values;

  @override
  Widget childForSlot(HomeOverviewSlot slot) => switch (slot) {
    HomeOverviewSlot.fasting => fasting,
    HomeOverviewSlot.dashboard => dashboard,
    HomeOverviewSlot.quickLog => quickLog,
    HomeOverviewSlot.hint => hint,
  };

  @override
  SlottedContainerRenderObjectMixin<HomeOverviewSlot, RenderBox>
  createRenderObject(BuildContext context) => RenderHomeOverview(
    HomeViewport._reachableHeightOf(context),
    FastingHomeChip.heightOf(context),
  );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHomeOverview renderObject,
  ) {
    renderObject
      ..reachableHeight = HomeViewport._reachableHeightOf(context)
      ..fastingHeight = FastingHomeChip.heightOf(context);
  }
}

/// Made for a vertical list: it needs a bounded width, takes the height it
/// needs, and does not answer intrinsic or dry layout queries.
class RenderHomeOverview extends RenderBox
    with SlottedContainerRenderObjectMixin<HomeOverviewSlot, RenderBox> {
  RenderHomeOverview(this._reachableHeight, this._fastingHeight);

  double _reachableHeight;
  set reachableHeight(double value) {
    if (value == _reachableHeight) return;
    _reachableHeight = value;
    markNeedsLayout();
  }

  /// The height to keep free for the fasting chip while there is none. It
  /// loads after the first frame, and the row must not change place then.
  double _fastingHeight;
  set fastingHeight(double value) {
    if (value == _fastingHeight) return;
    _fastingHeight = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    assert(constraints.hasBoundedWidth && !constraints.hasBoundedHeight);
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
      place(HomeOverviewSlot.hint);
      place(HomeOverviewSlot.fasting);
      y += Dimens.spacing8;
      place(HomeOverviewSlot.dashboard);
    }
    size = Size(width, y);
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
