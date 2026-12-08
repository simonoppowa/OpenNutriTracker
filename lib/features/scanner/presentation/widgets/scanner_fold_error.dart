import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/presentation/adaptive/fold_split.dart';

/// A [MobileScanner.errorBuilder] for a preview split by iPhone Duo's fold,
/// or null (the package's own message) when [columns] is null.
///
/// The package centres its message across the preview, which puts it on the
/// fold in the book pose. This draws the same message, white on black, in
/// the leading column instead. The preview must span the [columns]' width.
Widget Function(BuildContext, MobileScannerException)? scannerFoldErrorBuilder(
  FoldColumns? columns,
) {
  if (columns == null) return null;
  return (context, error) => ColoredBox(
    color: Colors.black,
    child: columns.row(
      context,
      leading: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Icon(Icons.error, color: Colors.white),
            ),
            Text(
              error.errorCode.message,
              style: const TextStyle(color: Colors.white),
              textAlign: TextAlign.center,
            ),
            if (error.errorDetails?.message case final String message)
              Text(
                message,
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center,
              ),
          ],
        ),
      ),
      trailing: const SizedBox.shrink(),
    ),
  );
}
