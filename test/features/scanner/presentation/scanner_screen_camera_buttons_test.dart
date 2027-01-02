import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/features/scanner/presentation/scanner_bloc.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_camera.dart';

/// The flash and camera-flip buttons, and the stop and start when the app goes
/// to the background, on the real [MobileScannerController]. It throws when it
/// is used too early, and nobody awaits those calls.
void main() {
  late FakeCamera camera;

  setUp(() {
    final realCamera = MobileScannerPlatform.instance;
    camera = FakeCamera();
    MobileScannerPlatform.instance = camera;
    MobileScannerController.resetPlatformSessionOwner();
    addTearDown(() => MobileScannerPlatform.instance = realCamera);
    locator.registerFactory<ScannerBloc>(
      () => ScannerBloc(_FakeSearch(), _FakeGetConfig()),
    );
  });

  tearDown(() async => locator.reset());

  Future<void> openScanner(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          settings: RouteSettings(
            arguments: ScannerScreenArguments(
              DateTime(2026, 5, 21),
              IntakeTypeEntity.breakfast,
            ),
          ),
          builder: (_) => const ScannerScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final flashOff = find.widgetWithIcon(IconButton, Icons.flash_off_rounded);
  final flashOn = find.widgetWithIcon(IconButton, Icons.flash_on_rounded);
  final flip = find.widgetWithIcon(
    IconButton,
    Icons.flip_camera_android_rounded,
  );

  bool isEnabled(WidgetTester tester, Finder button) =>
      tester.widget<IconButton>(button).onPressed != null;

  void sendToBackground(WidgetTester tester) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  }

  void bringBack(WidgetTester tester) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  group('before the camera runs', () {
    // As long as the permission prompt is open.
    setUp(() => camera.holdStart = true);

    testWidgets('the flash button does nothing', (tester) async {
      await openScanner(tester);
      await tester.tap(flashOff);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(isEnabled(tester, flashOff), isFalse);
      expect(camera.calls, ['start back']);
    });

    testWidgets('the flip button does nothing', (tester) async {
      await openScanner(tester);
      await tester.tap(flip);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(isEnabled(tester, flip), isFalse);
      expect(camera.calls, ['start back']);
    });

    testWidgets('both work once it does', (tester) async {
      await openScanner(tester);
      camera.finishStart();
      await tester.pumpAndSettle();

      expect(isEnabled(tester, flashOff), isTrue);
      expect(isEnabled(tester, flip), isTrue);
    });
  });

  testWidgets('without the camera permission both buttons are off', (
    tester,
  ) async {
    camera.startError = const MobileScannerException(
      errorCode: MobileScannerErrorCode.permissionDenied,
    );
    await openScanner(tester);
    await tester.tap(flashOff);
    await tester.tap(flip);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(isEnabled(tester, flashOff), isFalse);
    expect(isEnabled(tester, flip), isFalse);
    expect(camera.calls, ['start back']);
  });

  testWidgets('a camera without a torch has the flash button off', (
    tester,
  ) async {
    camera.torches.remove(CameraFacing.front);
    await openScanner(tester);
    expect(isEnabled(tester, flashOff), isTrue);

    await tester.tap(flip);
    await tester.pumpAndSettle();
    expect(isEnabled(tester, flashOff), isFalse);
    expect(isEnabled(tester, flip), isTrue);

    await tester.tap(flip);
    await tester.pumpAndSettle();
    expect(isEnabled(tester, flashOff), isTrue);
  });

  testWidgets('the flash goes on and off', (tester) async {
    await openScanner(tester);

    await tester.tap(flashOff);
    await tester.pumpAndSettle();
    expect(flashOn, findsOneWidget);
    expect(isEnabled(tester, flashOn), isTrue);

    await tester.tap(flashOn);
    await tester.pumpAndSettle();
    expect(flashOff, findsOneWidget);
    expect(camera.calls, ['start back', 'torch', 'torch']);
  });

  testWidgets('a torch the system refuses throws nothing', (tester) async {
    camera.torchError = PlatformException(code: 'MOBILE_SCANNER_GENERIC_ERROR');
    await openScanner(tester);
    await tester.tap(flashOff);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(flashOff, findsOneWidget);
  });

  testWidgets('two quick taps flip the camera once', (tester) async {
    await openScanner(tester);
    // As on a phone, neither closing nor opening a camera is instant.
    camera.stopTime = const Duration(milliseconds: 50);
    camera.holdStart = true;
    // No frame in between, so the button cannot look disabled yet.
    await tester.tap(flip);
    await tester.tap(flip);
    await tester.pump(camera.stopTime);
    expect(tester.takeException(), isNull);
    camera.finishStart();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(camera.calls, ['start back', 'stop', 'start front']);
  });

  testWidgets('leaving the app stops the camera, coming back starts it', (
    tester,
  ) async {
    await openScanner(tester);
    sendToBackground(tester);
    await tester.pump();
    bringBack(tester);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(camera.calls, ['start back', 'stop', 'start back']);
    expect(isEnabled(tester, flashOff), isTrue);
  });

  testWidgets('leaving again while the camera restarts throws nothing', (
    tester,
  ) async {
    await openScanner(tester);
    camera.holdStart = true;
    sendToBackground(tester);
    await tester.pump();
    bringBack(tester);
    await tester.pump();
    sendToBackground(tester);
    await tester.pump();
    bringBack(tester);
    await tester.pump();
    expect(tester.takeException(), isNull);

    camera.finishStart();
    await tester.pumpAndSettle();
    expect(isEnabled(tester, flashOff), isTrue);
  });
}

class _FakeSearch extends Fake implements SearchProductByBarcodeUseCase {}

class _FakeGetConfig extends Fake implements GetConfigUsecase {}
