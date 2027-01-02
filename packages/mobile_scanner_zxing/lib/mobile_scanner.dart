/// The part of `mobile_scanner`'s API that the app uses, on ZXing-C++ instead
/// of ML Kit. The F-Droid build swaps it in, see README.md.
library;

import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_zxing/flutter_zxing.dart' show Code, Codes, Format;
import 'package:flutter_zxing/flutter_zxing.dart' as zxing show ReaderWidget;

enum BarcodeFormat {
  ean13(Format.ean13),
  ean8(Format.ean8),
  upcA(Format.upca),
  upcE(Format.upce),
  qrCode(Format.qrCode);

  const BarcodeFormat(this._zxing);

  final int _zxing;
}

enum BarcodeType { product, text }

enum TorchState { auto, off, on, unavailable }

class Barcode {
  const Barcode({this.rawValue, this.type = BarcodeType.text});

  final String? rawValue;
  final BarcodeType type;
}

class BarcodeCapture {
  const BarcodeCapture({this.barcodes = const []});

  final List<Barcode> barcodes;
}

/// The formats to look for. None asked for means every one the app can use:
/// the others (Code 39, ITF, ...) only add misreads.
@visibleForTesting
int zxingFormats(List<BarcodeFormat> formats) =>
    (formats.isEmpty ? BarcodeFormat.values : formats).fold(
      Format.none,
      (all, format) => all | format._zxing,
    );

@visibleForTesting
BarcodeCapture captureOf(Codes codes) => BarcodeCapture(
  barcodes: [
    for (final code in codes.codes)
      if (code.isValid && (code.text ?? '').isNotEmpty) _barcodeOf(code),
  ],
);

Barcode _barcodeOf(Code code) {
  final text = code.text!;
  return switch (code.format) {
    Format.ean8 => Barcode(rawValue: text, type: BarcodeType.product),
    // ZXing writes a UPC as an EAN-13 with a leading 0, and calls it one too
    // when it looks for both. The app stores and looks up the 12 digits that
    // ML Kit returns.
    Format.ean13 || Format.upca || Format.upce => Barcode(
      rawValue: text.length == 13 && text.startsWith('0')
          ? text.substring(1)
          : text,
      type: BarcodeType.product,
    ),
    _ => Barcode(rawValue: text),
  };
}

enum MobileScannerErrorCode { genericError, permissionDenied }

class MobileScannerException implements Exception {
  const MobileScannerException({required this.errorCode, this.errorDetails});

  final MobileScannerErrorCode errorCode;
  final MobileScannerErrorDetails? errorDetails;
}

class MobileScannerErrorDetails {
  const MobileScannerErrorDetails({this.message});

  final String? message;
}

class MobileScannerState {
  const MobileScannerState._({
    this.hasCameraPermission = false,
    this.torchState = TorchState.unavailable,
    this.isRunning = true,
    this.lens = CameraLensDirection.back,
    this.error,
  });

  /// False until the camera has opened, or failed for another reason.
  final bool hasCameraPermission;
  final TorchState torchState;

  /// Whether the camera should be open while a [MobileScanner] is on screen.
  /// False after an [error], as in mobile_scanner.
  final bool isRunning;
  final CameraLensDirection lens;
  final MobileScannerException? error;
}

class MobileScannerController extends ValueNotifier<MobileScannerState> {
  MobileScannerController({this.formats = const []})
    : super(const MobileScannerState._());

  final List<BarcodeFormat> formats;

  CameraController? _camera;
  bool _isDisposed = false;

  Future<void> start() async {
    if (value.isRunning && value.error == null) return;
    _reset(isRunning: true);
  }

  Future<void> stop() async => _reset(isRunning: false);

  Future<void> switchCamera() async => _reset(
    isRunning: value.isRunning,
    lens: value.lens == CameraLensDirection.back
        ? CameraLensDirection.front
        : CameraLensDirection.back,
  );

  Future<void> toggleTorch() async {
    final camera = _camera;
    if (camera == null || _isDisposed) return;
    final turnOn = value.torchState != TorchState.on;
    TorchState torch;
    try {
      await camera.setFlashMode(turnOn ? FlashMode.torch : FlashMode.off);
      torch = turnOn ? TorchState.on : TorchState.off;
    } on Exception {
      // A camera without a torch, or one that was closed meanwhile.
      torch = TorchState.unavailable;
    }
    if (identical(camera, _camera)) _opened(torch);
  }

  void _reset({required bool isRunning, CameraLensDirection? lens}) {
    _camera = null;
    _set(
      MobileScannerState._(
        hasCameraPermission: value.hasCameraPermission,
        isRunning: isRunning,
        lens: lens ?? value.lens,
      ),
    );
  }

  void _onCamera(CameraController? camera, Exception? error) {
    // Opened just as the screen stopped it, or after an error: the reader
    // closes it again.
    if (!value.isRunning) return;
    _camera = camera;
    if (camera != null) return _opened(TorchState.off);
    final isDenied =
        error is CameraException && error.code.startsWith('CameraAccess');
    _set(
      MobileScannerState._(
        hasCameraPermission: !isDenied,
        isRunning: false,
        // The back camera again, as in mobile_scanner: a front camera that
        // fails must not be the only one tried from here on.
        lens: CameraLensDirection.back,
        error: MobileScannerException(
          errorCode: isDenied
              ? MobileScannerErrorCode.permissionDenied
              : MobileScannerErrorCode.genericError,
          errorDetails: MobileScannerErrorDetails(
            message: isDenied
                ? 'Camera permission denied.'
                : error is CameraException
                ? error.description ?? error.code
                : '$error',
          ),
        ),
      ),
    );
  }

  void _opened(TorchState torch) => _set(
    MobileScannerState._(
      hasCameraPermission: true,
      torchState: torch,
      lens: value.lens,
    ),
  );

  void _set(MobileScannerState state) {
    if (!_isDisposed) value = state;
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _camera = null;
    super.dispose();
  }
}

class MobileScanner extends StatelessWidget {
  const MobileScanner({super.key, required this.controller, this.onDetect});

  final MobileScannerController controller;
  final void Function(BarcodeCapture capture)? onDetect;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, state, _) {
        if (state.error?.errorDetails?.message case final message?) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                const Icon(Icons.error, color: Colors.white),
                Text(message, style: const TextStyle(color: Colors.white)),
              ],
            ),
          );
        }
        if (!state.isRunning) return const SizedBox.expand();
        return zxing.ReaderWidget(
          // Reads the whole picture rather than a square in the middle.
          isMultiScan: true,
          onMultiScan: (codes) {
            final capture = captureOf(codes);
            if (capture.barcodes.isNotEmpty) onDetect?.call(capture);
          },
          onControllerCreated: controller._onCamera,
          lensDirection: state.lens,
          codeFormat: zxingFormats(controller.formats),
          tryHarder: true,
          tryDownscale: true,
          // mobile_scanner's own pause between two pictures.
          scanDelay: const Duration(milliseconds: 250),
          showScannerOverlay: false,
          showFlashlight: false,
          showGallery: false,
          showToggleCamera: false,
          allowPinchZoom: false,
        );
      },
    ),
  );
}
