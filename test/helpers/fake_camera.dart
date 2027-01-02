import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// A phone with a back and a front camera. Only this is faked: the controller
/// that decides what throws is the package's own.
class FakeCamera extends MobileScannerPlatform {
  final calls = <String>[];
  final torches = {CameraFacing.back, CameraFacing.front};
  MobileScannerException? startError;
  PlatformException? torchError;

  /// Whether [start] waits for [finishStart].
  bool holdStart = false;
  Completer<void>? _start;

  Duration? stopTime;

  StreamController<TorchState>? _torchStates;
  bool _isTorchOn = false;

  void finishStart() => _start!.complete();

  @override
  Stream<BarcodeCapture?> get barcodesStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Stream<TorchState> get torchStateStream =>
      (_torchStates = StreamController<TorchState>()).stream;

  @override
  Widget buildCameraView() => const SizedBox();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    final facing = startOptions.cameraDirection;
    calls.add('start ${facing.name}');
    if (holdStart) await (_start = Completer<void>()).future;
    if (startError != null) throw startError!;
    _isTorchOn = false;
    return MobileScannerViewAttributes(
      cameraDirection: facing,
      currentTorchMode: torches.contains(facing)
          ? TorchState.off
          : TorchState.unavailable,
      numberOfCameras: 2,
      size: const Size(480, 640),
    );
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    if (stopTime != null) await Future<void>.delayed(stopTime!);
  }

  @override
  Future<void> toggleTorch() async {
    calls.add('torch');
    if (torchError != null) throw torchError!;
    _isTorchOn = !_isTorchOn;
    _torchStates!.add(_isTorchOn ? TorchState.on : TorchState.off);
  }

  @override
  Future<void> dispose() async {}
}
