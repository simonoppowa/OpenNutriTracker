import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/quick_snack/presentation/quick_snack_flow.dart';
import 'package:opennutritracker/features/quick_snack/presentation/widgets/quick_snack_panel.dart';
import 'package:opennutritracker/features/quick_snack/util/package_share.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Adds the quick snack to the + button in [child]: a long press opens the
/// shares of a package above it (#1677). A tap still reaches the button.
///
/// The finger can slide onto a share and lift there, or lift anywhere else
/// and tap one. A screen reader gets the same as an action on the button.
class QuickSnackLongPress extends StatefulWidget {
  final Widget child;

  /// The past or coming day the snack goes to, read when a share is chosen.
  /// Null logs it now.
  final DateTime? Function()? pickedDay;

  const QuickSnackLongPress({super.key, required this.child, this.pickedDay});

  @override
  State<QuickSnackLongPress> createState() => _QuickSnackLongPressState();
}

class _QuickSnackLongPressState extends State<QuickSnackLongPress> {
  static const _maxPanelWidth = 420.0;

  final _shareKeys = {
    for (final eighths in packageShareLabels.keys) eighths: GlobalKey(),
  };
  final _hovered = ValueNotifier<int?>(null);

  // An overlay entry rather than a route: pushing a route cancels the touch
  // that opened it, and with it the slide onto a share.
  OverlayEntry? _panel;
  Size? _screenSize;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The entry would stay on top of a screen opened over this one, and in
    // the old place after a rotation.
    final screenSize = MediaQuery.sizeOf(context);
    if (ModalRoute.isCurrentOf(context) == false || screenSize != _screenSize) {
      _removePanel();
    }
    _screenSize = screenSize;
  }

  @override
  void dispose() {
    _removePanel();
    _hovered.dispose();
    super.dispose();
  }

  void _open() {
    if (_panel != null) return;
    Feedback.forLongPress(context);
    _hovered.value = null;
    final panel = OverlayEntry(builder: _buildPanel);
    Overlay.of(context).insert(panel);
    setState(() => _panel = panel);
  }

  void _close() {
    if (_panel == null) return;
    setState(_removePanel);
  }

  void _removePanel() {
    _panel
      ?..remove()
      ..dispose();
    _panel = null;
  }

  void _choose(int eighths) {
    // The panel leaves with the next frame, so a second tap can still land.
    if (_panel == null) return;
    _close();
    unawaited(
      startQuickSnack(context, eighths, pickedDay: widget.pickedDay?.call()),
    );
  }

  void _onSlide(LongPressMoveUpdateDetails details) {
    final share = _shareAt(details.globalPosition);
    if (share == _hovered.value) return;
    _hovered.value = share;
    if (share != null) HapticFeedback.selectionClick();
  }

  void _onLift(LongPressEndDetails details) {
    final share = _hovered.value;
    if (share != null) _choose(share);
  }

  int? _shareAt(Offset position) {
    for (final MapEntry(key: eighths, value: key) in _shareKeys.entries) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box != null &&
          box.hasSize &&
          box.size.contains(box.globalToLocal(position))) {
        return eighths;
      }
    }
    return null;
  }

  Widget _buildPanel(BuildContext overlayContext) {
    final button = context.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final buttonTop = button.localToGlobal(Offset.zero, ancestor: overlay).dy;
    final topInset = MediaQuery.paddingOf(overlayContext).top;
    return Stack(
      children: [
        ModalBarrier(
          color: Colors.black54,
          onDismiss: _close,
          semanticsLabel: MaterialLocalizations.of(
            overlayContext,
          ).modalBarrierDismissLabel,
        ),
        Positioned(
          left: Dimens.spacing16,
          right: Dimens.spacing16,
          bottom: overlay.size.height - buttonTop + Dimens.spacing16,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: _maxPanelWidth,
                maxHeight: max(0, buttonTop - topInset - Dimens.spacing32),
              ),
              child: QuickSnackPanel(
                shareKeys: _shareKeys,
                hovered: _hovered,
                onChosen: _choose,
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _panel == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      // Merged, so that the actions belong to the button a screen reader
      // stops on and not to a nameless stop around it.
      child: MergeSemantics(
        child: Semantics(
          customSemanticsActions: {
            CustomSemanticsAction(label: S.of(context).quickSnackTitle): _open,
          },
          child: GestureDetector(
            onLongPressStart: (_) => _open(),
            onLongPressMoveUpdate: _onSlide,
            onLongPressEnd: _onLift,
            // The button's label bubble was what a long press showed. It
            // still shows under a mouse pointer and is still read aloud.
            child: TooltipTheme(
              data: TooltipTheme.of(
                context,
              ).copyWith(triggerMode: TooltipTriggerMode.manual),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
