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

  // The one list, and the leading list once split, share a scroll position.
  final _listKey = GlobalKey();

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
    return FoldColumnsBuilder(
      builder: (context, columns) {
        if (columns == null) {
          return ListView(
            key: _listKey,
            padding: widget.padding,
            children: [...leading, ...trailing],
          );
        }
        return columns.row(
          context,
          leading: ListView(
            key: _listKey,
            primary: Directionality.of(context) == TextDirection.ltr,
            padding: widget.padding,
            children: leading,
          ),
          trailing: ListView(
            primary: Directionality.of(context) == TextDirection.rtl,
            padding: widget.padding,
            children: trailing,
          ),
        );
      },
    );
  }
}

/// Builds with the fold's two [FoldColumns] when this box is split by a fold
/// running top to bottom (iPhone Duo open like a book), or with null.
///
/// For content that doesn't scroll as a list, e.g. a tab bar or a search
/// field above results: lay it out with [FoldColumns.row] so nothing sits
/// on the fold. The box must span the full width of the coordinate space its
/// [DeviceLayoutScope] describes, e.g. a page body or app bar.
class FoldColumnsBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, FoldColumns? columns) builder;

  const FoldColumnsBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    final fold = DeviceLayoutScope.of(context).anyFold;
    return LayoutBuilder(
      builder: (context, constraints) => builder(
        context,
        fold == null ? null : FoldColumns.resolve(fold, constraints.maxWidth),
      ),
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

  /// [leading] and [trailing] either side of the fold, each in a
  /// [MediaQuery] the width of its column (for children that size themselves
  /// off the screen width). Right-to-left text swaps the columns.
  Widget row(
    BuildContext context, {
    required Widget leading,
    required Widget trailing,
    CrossAxisAlignment crossAxisAlignment = CrossAxisAlignment.stretch,
  }) {
    final mediaQuery = MediaQuery.of(context);
    Widget column(double width, Widget child) => SizedBox(
      width: width,
      child: MediaQuery(
        data: mediaQuery.copyWith(size: Size(width, mediaQuery.size.height)),
        child: child,
      ),
    );
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return Row(
      textDirection: TextDirection.ltr,
      crossAxisAlignment: crossAxisAlignment,
      children: [
        column(left, isRtl ? trailing : leading),
        SizedBox(width: gap),
        column(right, isRtl ? leading : trailing),
      ],
    );
  }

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

  /// [row] for slivers, e.g. a detail page's body under its app bar in a
  /// [CustomScrollView].
  Widget sliverRow(
    BuildContext context, {
    required Widget leading,
    required Widget trailing,
  }) {
    // SliverCrossAxisGroup lays its slivers out left to right whatever the
    // text direction.
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return SliverCrossAxisGroup(
      slivers: [
        SliverConstrainedCrossAxis(
          maxExtent: left,
          sliver: isRtl ? trailing : leading,
        ),
        SliverConstrainedCrossAxis(
          maxExtent: gap,
          sliver: const SliverToBoxAdapter(),
        ),
        SliverConstrainedCrossAxis(
          maxExtent: right,
          sliver: isRtl ? leading : trailing,
        ),
      ],
    );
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
