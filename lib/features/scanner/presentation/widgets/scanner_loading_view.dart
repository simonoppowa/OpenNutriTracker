import 'dart:async';

import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';

/// The spinner of a barcode lookup. After [offerAfter] it shows
/// [keepForLater] too: on a connection that is there but barely, the lookup
/// runs into its timeouts for minutes, and the user is standing in a shop.
class ScannerLoadingView extends StatefulWidget {
  /// Null where a barcode cannot be kept.
  final Widget? keepForLater;

  const ScannerLoadingView({super.key, this.keepForLater});

  static const offerAfter = Duration(seconds: 6);

  @override
  State<ScannerLoadingView> createState() => _ScannerLoadingViewState();
}

class _ScannerLoadingViewState extends State<ScannerLoadingView> {
  Timer? _timer;
  bool _isSlow = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(
      ScannerLoadingView.offerAfter,
      () => setState(() => _isSlow = true),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keepForLater = widget.keepForLater;
    if (!_isSlow || keepForLater == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: Dimens.spacing24),
            keepForLater,
          ],
        ),
      ),
    );
  }
}
