import 'dart:math';

import 'package:flutter/material.dart';

/// The [SafeArea] for the content of a `Scaffold.bottomSheet`.
///
/// Material centres a bottom sheet and caps its width, so in landscape it can
/// stand clear of a camera cutout at the side of the screen. A plain
/// [SafeArea] pads for the cutout anyway, and the content sits off-centre in
/// the sheet. This one pads by the part of the side inset that reaches under
/// the sheet: all of it when the sheet fills the width, none when it is clear.
///
/// The top is left alone, since the sheet's rounded edge handles that side.
class BottomSheetSafeArea extends StatelessWidget {
  final Widget child;

  const BottomSheetSafeArea({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    return LayoutBuilder(
      builder: (context, constraints) {
        final beside = max(0.0, (screenWidth - constraints.maxWidth) / 2);
        return Padding(
          padding: EdgeInsets.only(
            left: max(0.0, insets.left - beside),
            right: max(0.0, insets.right - beside),
            bottom: insets.bottom,
          ),
          child: MediaQuery.removePadding(
            context: context,
            removeLeft: true,
            removeRight: true,
            removeBottom: true,
            child: child,
          ),
        );
      },
    );
  }
}
