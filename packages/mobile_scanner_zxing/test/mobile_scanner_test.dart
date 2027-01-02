import 'dart:async';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/flutter_zxing.dart' show Code, Codes, Format;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

void main() {
  group('captureOf', () {
    Barcode only(int format, String text) => captureOf(
      Codes(
        codes: [Code(text: text, isValid: true, format: format)],
      ),
    ).barcodes.single;

    test('an EAN keeps its digits and is a product', () {
      final ean13 = only(Format.ean13, '4006381333931');
      expect(ean13.rawValue, '4006381333931');
      expect(ean13.type, BarcodeType.product);
      final ean8 = only(Format.ean8, '96385074');
      expect(ean8.rawValue, '96385074');
      expect(ean8.type, BarcodeType.product);
    });

    test('a UPC-A has its 12 printed digits, as with ML Kit', () {
      // ZXing calls the same bars EAN-13 when it looks for both.
      for (final format in [Format.upca, Format.ean13]) {
        final upc = only(format, '0036000291452');
        expect(upc.rawValue, '036000291452');
        expect(upc.type, BarcodeType.product);
      }
    });

    test('a UPC-E is written out as the UPC-A it stands for', () {
      final upc = only(Format.upce, '0042100005264');
      expect(upc.rawValue, '042100005264');
      expect(upc.type, BarcodeType.product);
    });

    test('a UPC-A that already has 12 digits keeps them', () {
      expect(only(Format.upca, '036000291452').rawValue, '036000291452');
    });

    test('a QR code is text, and its content is not touched', () {
      final qr = only(Format.qrCode, '0036000291452');
      expect(qr.rawValue, '0036000291452');
      expect(qr.type, BarcodeType.text);
    });

    test('unreadable codes are left out, the others stay in order', () {
      final capture = captureOf(
        Codes(
          codes: [
            Code(text: 'damaged', format: Format.qrCode),
            Code(isValid: true, format: Format.qrCode),
            Code(text: '', isValid: true, format: Format.qrCode),
            Code(text: 'a', isValid: true, format: Format.qrCode),
            Code(text: '4006381333931', isValid: true, format: Format.ean13),
          ],
        ),
      );
      expect(capture.barcodes.map((b) => b.rawValue), ['a', '4006381333931']);
    });
  });

  test('formats are product codes and QR unless the screen asks for less', () {
    expect(
      zxingFormats(const []),
      Format.ean13 | Format.ean8 | Format.upca | Format.upce | Format.qrCode,
    );
    expect(zxingFormats(const [BarcodeFormat.qrCode]), Format.qrCode);
  });

  group('MobileScanner', () {
    late _FakeCamera camera;
    late MobileScannerController controller;

    setUp(() {
      camera = _FakeCamera();
      CameraPlatform.instance = camera;
      controller = MobileScannerController();
    });

    Future<void> settle(WidgetTester tester) async {
      // The reader waits up to 300 ms around opening the camera.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        // Closing a stream finishes outside the test's fake clock.
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }
    }

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(home: MobileScanner(controller: controller)),
      );
      await settle(tester);
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await controller.dispose();
      await tester.pump(const Duration(seconds: 5));
    }

    testWidgets('opens the back camera', (tester) async {
      expect(controller.value.hasCameraPermission, isFalse);
      await open(tester);

      expect(camera.opened, ['back']);
      expect(controller.value.hasCameraPermission, isTrue);
      expect(controller.value.torchState, TorchState.off);
      await close(tester);
    });

    testWidgets('a refused camera is said on the screen', (tester) async {
      camera.error = PlatformException(
        code: 'CameraAccessDenied',
        message: 'Camera access permission was denied.',
      );
      await open(tester);

      expect(find.text('Camera permission denied.'), findsOneWidget);
      expect(
        controller.value.error!.errorCode,
        MobileScannerErrorCode.permissionDenied,
      );
      expect(controller.value.hasCameraPermission, isFalse);
      await close(tester);
    });

    testWidgets('a refused camera is not running, and start tries again', (
      tester,
    ) async {
      camera.error = PlatformException(code: 'CameraAccessDenied');
      await open(tester);
      // The scan screen offers the other camera only while this is true.
      expect(controller.value.isRunning, isFalse);

      // The way back from the system settings: start, with no stop before it.
      camera.error = null;
      await controller.start();
      await settle(tester);

      expect(controller.value.error, isNull);
      expect(controller.value.isRunning, isTrue);
      expect(camera.opened, ['back']);
      await close(tester);
    });

    testWidgets('a front camera that fails gives way to the back one', (
      tester,
    ) async {
      await open(tester);
      camera.error = PlatformException(code: 'inUse', message: 'Camera in use');
      await controller.switchCamera();
      await settle(tester);
      expect(controller.value.error, isNotNull);

      camera.error = null;
      await controller.stop();
      await controller.start();
      await settle(tester);

      expect(controller.value.error, isNull);
      expect(camera.opened.last, 'back');
      await close(tester);
    });

    testWidgets('a busy camera is said, and coming back tries again', (
      tester,
    ) async {
      camera.error = PlatformException(code: 'inUse', message: 'Camera in use');
      await open(tester);
      expect(find.text('Camera in use'), findsOneWidget);
      expect(
        controller.value.error!.errorCode,
        MobileScannerErrorCode.genericError,
      );
      // The screens restart the camera only when this is true.
      expect(controller.value.hasCameraPermission, isTrue);

      camera.error = null;
      await controller.stop();
      await controller.start();
      await settle(tester);

      expect(find.text('Camera in use'), findsNothing);
      expect(camera.opened, ['back']);
      await close(tester);
    });

    testWidgets('the torch goes on and off', (tester) async {
      await open(tester);

      await controller.toggleTorch();
      expect(controller.value.torchState, TorchState.on);
      expect(camera.flash, FlashMode.torch);
      await controller.toggleTorch();
      expect(controller.value.torchState, TorchState.off);
      expect(camera.flash, FlashMode.off);
      await close(tester);
    });

    testWidgets('a camera without a torch is reported, not thrown', (
      tester,
    ) async {
      await open(tester);
      camera.torchFails = true;

      await controller.toggleTorch();
      expect(controller.value.torchState, TorchState.unavailable);
      await close(tester);
    });

    testWidgets('toggling the torch before the camera is open does nothing', (
      tester,
    ) async {
      await controller.toggleTorch();
      expect(controller.value.torchState, TorchState.unavailable);
      await controller.dispose();
    });

    testWidgets('switching the camera opens the other one, torch off', (
      tester,
    ) async {
      await open(tester);
      await controller.toggleTorch();

      await controller.switchCamera();
      await settle(tester);
      expect(camera.opened, ['back', 'front']);
      expect(controller.value.torchState, TorchState.off);

      await controller.switchCamera();
      await settle(tester);
      expect(camera.opened, ['back', 'front', 'back']);
      await close(tester);
    });

    testWidgets('stop closes the camera, start opens it again', (tester) async {
      await open(tester);
      await controller.stop();
      await settle(tester);
      expect(camera.closed, 1);

      await controller.start();
      await settle(tester);
      expect(camera.opened, ['back', 'back']);
      await close(tester);
    });

    testWidgets('a camera that opens after the screen has gone is ignored', (
      tester,
    ) async {
      camera.hold = Completer<void>();
      await open(tester);
      await tester.pumpWidget(const SizedBox());
      await controller.dispose();

      camera.hold!.complete();
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
      // Every call after dispose is harmless too.
      await controller.toggleTorch();
      await controller.switchCamera();
      await controller.start();
      await controller.stop();
    });
  });
}

class _FakeCamera extends CameraPlatform with MockPlatformInterfaceMixin {
  final opened = <String>[];
  int closed = 0;
  FlashMode? flash;
  bool torchFails = false;
  PlatformException? error;
  Completer<void>? hold;
  final _frames = StreamController<CameraImageData>.broadcast();

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'front',
      lensDirection: CameraLensDirection.front,
      sensorOrientation: 270,
    ),
    CameraDescription(
      name: 'back',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 90,
    ),
  ];

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings? mediaSettings,
  ) async {
    await hold?.future;
    if (error != null) throw error!;
    opened.add(cameraDescription.name);
    return opened.length;
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        CameraInitializedEvent(
          cameraId,
          1920,
          1080,
          ExposureMode.auto,
          false,
          FocusMode.auto,
          false,
        ),
      );

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {}

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      StreamController<Never>().stream;

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      StreamController<Never>().stream;

  @override
  Stream<CameraClosingEvent> onCameraClosing(int cameraId) =>
      StreamController<Never>().stream;

  @override
  bool supportsImageStreaming() => true;

  @override
  Stream<CameraImageData> onStreamedFrameAvailable(
    int cameraId, {
    CameraImageStreamOptions? options,
  }) => _frames.stream;

  @override
  Future<double> getMaxZoomLevel(int cameraId) async => 1;

  @override
  Future<double> getMinZoomLevel(int cameraId) async => 1;

  @override
  Future<void> setZoomLevel(int cameraId, double zoom) async {}

  @override
  Future<void> setFlashMode(int cameraId, FlashMode mode) async {
    if (torchFails) {
      throw PlatformException(code: 'setFlashModeFailed');
    }
    flash = mode;
  }

  @override
  Widget buildPreview(int cameraId) => const SizedBox();

  @override
  Future<void> dispose(int cameraId) async {
    closed++;
  }
}
