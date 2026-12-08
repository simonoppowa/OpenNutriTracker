import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';

/// A scrolling list that splits into two columns along iPhone Duo's fold.
///
/// On a device with a fold running top to bottom, [leading] scrolls on one
/// side of it and [trailing] on the other, and the fold itself (including the
/// margins UIKit asks touch targets to keep from it) stays empty. The split
/// stays put whether the device is flat or partly folded, so folding never
/// moves content. Anywhere else the two lists are one [ListView], exactly as
/// on a phone.
///
/// The widget must span the full width of the coordinate space its
/// [DeviceLayoutScope] describes (a tab body does).
class FoldSplit extends StatefulWidget {
  final List<Widget> leading;
  final List<Widget> trailing;
  final EdgeInsetsGeometry? padding;

  /// The narrowest a column may get before the split gives up.
  static const minColumnWidth = 300.0;

  const FoldSplit({
    super.key,
    required this.leading,
    required this.trailing,
    this.padding,
  });

  @override
  State<FoldSplit> createState() => _FoldSplitState();
}

class _FoldSplitState extends State<FoldSplit> {
  // One key per child position, so a child keeps its State when the device
  // opens or turns and it moves between one list and two.
  final _keys = <GlobalKey>[];

  List<Widget> _keyed(List<Widget> children, int first) {
    while (_keys.length < first + children.length) {
      _keys.add(GlobalKey());
    }
    return [
      for (final (i, child) in children.indexed)
        KeyedSubtree(key: _keys[first + i], child: child),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final leading = _keyed(widget.leading, 0);
    final trailing = _keyed(widget.trailing, widget.leading.length);
    final fold = DeviceLayoutScope.of(context).anyFold;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = fold == null
            ? null
            : FoldColumns.resolve(fold, constraints.maxWidth);
        if (columns == null) {
          return ListView(
            padding: widget.padding,
            children: [...leading, ...trailing],
          );
        }
        final mediaQuery = MediaQuery.of(context);
        Widget column(double width, List<Widget> children, bool primary) {
          return SizedBox(
            width: width,
            child: MediaQuery(
              // Children that size themselves off the screen width get
              // their column's instead.
              data: mediaQuery.copyWith(
                size: Size(width, mediaQuery.size.height),
              ),
              child: ListView(
                primary: primary,
                padding: widget.padding,
                children: children,
              ),
            ),
          );
        }

        final isRtl = Directionality.of(context) == TextDirection.rtl;
        return Row(
          textDirection: TextDirection.ltr,
          children: [
            column(columns.left, isRtl ? trailing : leading, !isRtl),
            SizedBox(width: columns.gap),
            column(columns.right, isRtl ? leading : trailing, isRtl),
          ],
        );
      },
    );
  }
}

/// The two column widths, left to right, beside a [fold] in a box
/// [width] wide, or null when the fold doesn't run top to bottom through the
/// box or a column would be narrower than [FoldSplit.minColumnWidth].
@immutable
class FoldColumns {
  final double left;
  final double gap;
  final double right;

  const FoldColumns(this.left, this.gap, this.right);

  static FoldColumns? resolve(DeviceFold fold, double width) {
    final bounds = fold.bounds;
    if (!fold.isVertical || !width.isFinite) return null;
    final left = bounds.left;
    final right = width - bounds.right;
    if (left < FoldSplit.minColumnWidth || right < FoldSplit.minColumnWidth) {
      return null;
    }
    return FoldColumns(left, bounds.width, right);
  }

  @override
  bool operator ==(Object other) =>
      other is FoldColumns &&
      other.left == left &&
      other.gap == gap &&
      other.right == right;

  @override
  int get hashCode => Object.hash(left, gap, right);

  @override
  String toString() => 'FoldColumns($left | $gap | $right)';
}
