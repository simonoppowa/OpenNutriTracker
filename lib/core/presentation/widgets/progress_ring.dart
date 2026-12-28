import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// A ring that fills clockwise from the top up to [percent], with rounded ends.
///
/// A new [percent] always fills the ring again from empty. The ring draws
/// nothing a screen reader could read, so the caller has to say the value.
class ProgressRing extends StatefulWidget {
  /// How full the ring is, from 0 to 1.
  final double percent;

  /// Distance from the centre to the outer edge.
  final double radius;
  final double lineWidth;
  final Color backgroundColor;
  final Color progressColor;

  /// Whether the ring fills up from empty when it first appears. If not, it
  /// starts out showing [percent].
  final bool animateToInitialPercent;
  final Duration animationDuration;
  final Curve curve;

  /// Shown in the middle of the ring.
  final Widget? center;

  const ProgressRing({
    super.key,
    required this.percent,
    required this.radius,
    required this.lineWidth,
    required this.backgroundColor,
    required this.progressColor,
    this.animateToInitialPercent = true,
    this.animationDuration = const Duration(milliseconds: 500),
    this.curve = Curves.linear,
    this.center,
  }) : assert(percent >= 0 && percent <= 1);

  @override
  State<ProgressRing> createState() => _ProgressRingState();
}

class _ProgressRingState extends State<ProgressRing>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late final AnimationController _controller;

  // Without this, a ring scrolled out of a lazy list would be built anew on the
  // way back and fill up again.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.animationDuration,
    );
    if (widget.animateToInitialPercent) {
      _controller.forward();
    } else {
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(ProgressRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = widget.animationDuration;
    if (oldWidget.percent != widget.percent) _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final center = widget.center;
    return SizedBox.square(
      dimension: widget.radius * 2,
      child: CustomPaint(
        painter: _RingPainter(
          animation: _controller,
          curve: widget.curve,
          percent: widget.percent,
          radius: widget.radius,
          lineWidth: widget.lineWidth,
          backgroundColor: widget.backgroundColor,
          progressColor: widget.progressColor,
        ),
        child: center == null ? null : Center(child: center),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final Animation<double> animation;
  final Curve curve;
  final double percent;
  final double radius;
  final double lineWidth;
  final Color backgroundColor;
  final Color progressColor;

  _RingPainter({
    required this.animation,
    required this.curve,
    required this.percent,
    required this.radius,
    required this.lineWidth,
    required this.backgroundColor,
    required this.progressColor,
  }) : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    final ring = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: radius - lineWidth / 2,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = lineWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(
      ring.center,
      ring.width / 2,
      paint..color = backgroundColor,
    );
    // Also drawn at 0, where the round ends show as a dot at the top.
    canvas.drawArc(
      ring,
      -math.pi / 2,
      2 * math.pi * percent * curve.transform(animation.value),
      false,
      paint..color = progressColor,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      animation != oldDelegate.animation ||
      curve != oldDelegate.curve ||
      percent != oldDelegate.percent ||
      radius != oldDelegate.radius ||
      lineWidth != oldDelegate.lineWidth ||
      backgroundColor != oldDelegate.backgroundColor ||
      progressColor != oldDelegate.progressColor;
}
