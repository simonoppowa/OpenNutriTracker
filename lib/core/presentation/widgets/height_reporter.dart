import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Writes the laid-out height of [child] to [height], so that a page can
/// scroll clear of a sheet that covers its end.
class HeightReporter extends SingleChildRenderObjectWidget {
  final ValueNotifier<double> height;

  const HeightReporter({
    super.key,
    required this.height,
    required Widget super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHeightReporter(height);
}

class _RenderHeightReporter extends RenderProxyBox {
  final ValueNotifier<double> _height;

  _RenderHeightReporter(this._height);

  @override
  void performLayout() {
    super.performLayout();
    if (size.height == _height.value) return;
    // Not during layout: the listener rebuilds a widget.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) _height.value = size.height;
    });
  }
}
