import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/features/scanner/presentation/scanner_bloc.dart';
import 'package:opennutritracker/features/scanner/presentation/widgets/camera_denied_view.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_camera.dart';
import '../../../helpers/test_l10n.dart';

/// The way out of a refused camera, on the real [MobileScannerController].
void main() {
  late FakeCamera camera;
  late int opened;
  late Future<bool> Function() openSettings;

  setUp(() {
    final realCamera = MobileScannerPlatform.instance;
    camera = FakeCamera()
      ..startError = const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      );
    MobileScannerPlatform.instance = camera;
    MobileScannerController.resetPlatformSessionOwner();
    addTearDown(() => MobileScannerPlatform.instance = realCamera);
    opened = 0;
    openSettings = () async => true;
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
          builder: (_) => ScannerScreen(
            openSettings: () {
              opened++;
              return openSettings();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder settingsButton() =>
      find.bySemanticsIdentifier('scanner-open-settings');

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

  Future<void> leaveAndComeBack(WidgetTester tester) async {
    sendToBackground(tester);
    await tester.pump();
    bringBack(tester);
    await tester.pumpAndSettle();
  }

  testWidgets('a denied camera offers the settings', (tester) async {
    await openScanner(tester);
    expect(find.text(l10nEn.scannerCameraDeniedTitle), findsOneWidget);
    expect(find.text(l10nEn.scannerCameraDeniedHint), findsOneWidget);

    await tester.tap(settingsButton());
    await tester.pumpAndSettle();

    expect(opened, 1);
    expect(
      find.bySemanticsIdentifier('scanner-manual-entry-open'),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('two quick taps open the settings once', (tester) async {
    await openScanner(tester);
    await tester.tap(settingsButton());
    // Android answers at once, before the app is in the background.
    await tester.pump();
    await tester.tap(settingsButton());
    await tester.pumpAndSettle();

    expect(opened, 1);
  });

  testWidgets('closing the system prompt does not ask again', (tester) async {
    await openScanner(tester);
    await leaveAndComeBack(tester);

    expect(camera.calls, ['start back']);
    expect(find.byType(CameraDeniedView), findsOneWidget);
  });

  testWidgets('back from the settings the camera starts, once', (tester) async {
    await openScanner(tester);
    await tester.tap(settingsButton());
    await tester.pumpAndSettle();
    camera.startError = null;
    await leaveAndComeBack(tester);
    expect(find.byType(CameraDeniedView), findsNothing);
    expect(camera.calls, ['start back', 'start back']);

    await leaveAndComeBack(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(CameraDeniedView), findsNothing);
    // The second round is the usual stop and start of a running camera.
    expect(camera.calls, ['start back', 'start back', 'stop', 'start back']);
  });

  testWidgets('back without allowing it, the settings are offered again', (
    tester,
  ) async {
    await openScanner(tester);
    await tester.tap(settingsButton());
    await tester.pumpAndSettle();
    await leaveAndComeBack(tester);
    expect(find.byType(CameraDeniedView), findsOneWidget);
    expect(camera.calls, ['start back', 'start back']);

    // For example closing the system prompt that the start brought up.
    await leaveAndComeBack(tester);
    expect(camera.calls, ['start back', 'start back']);

    await tester.tap(settingsButton());
    await tester.pumpAndSettle();
    expect(opened, 2);
  });

  testWidgets('a prompt closed while the camera starts asks nothing more', (
    tester,
  ) async {
    await openScanner(tester);
    await tester.tap(settingsButton());
    await tester.pumpAndSettle();
    camera.holdStart = true;
    await leaveAndComeBack(tester);
    expect(camera.calls, ['start back', 'start back']);

    // The system prompt only takes the focus: inactive, then resumed.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    camera.finishStart();
    await tester.pumpAndSettle();

    expect(camera.calls, ['start back', 'start back']);
    expect(tester.takeException(), isNull);
    expect(find.byType(CameraDeniedView), findsOneWidget);
    await tester.tap(settingsButton());
    await tester.pumpAndSettle();
    expect(opened, 2);
  });

  testWidgets('says so when the settings do not open', (tester) async {
    openSettings = () async => false;
    await openScanner(tester);
    await tester.tap(settingsButton());
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.scannerOpenSettingsFailed), findsOneWidget);

    // Coming back later has nothing to do with the settings.
    await leaveAndComeBack(tester);
    expect(camera.calls, ['start back']);

    await tester.tap(settingsButton());
    await tester.pumpAndSettle();
    expect(opened, 2);
  });

  testWidgets('leaving the scanner before the settings answer throws nothing', (
    tester,
  ) async {
    final answer = Completer<bool>();
    openSettings = () => answer.future;
    await openScanner(tester);
    await tester.tap(settingsButton());
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    answer.complete(false);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('another camera error does not offer the settings', (
    tester,
  ) async {
    camera.startError = const MobileScannerException(
      errorCode: MobileScannerErrorCode.genericError,
    );
    await openScanner(tester);

    expect(find.byType(CameraDeniedView), findsNothing);
    expect(
      find.bySemanticsLabel(MobileScannerErrorCode.genericError.message),
      findsOneWidget,
    );
  });

  testWidgets('a screen reader reads the view, not the error behind it', (
    tester,
  ) async {
    await openScanner(tester);

    final labels = tester.semantics
        .simulatedAccessibilityTraversal()
        .map((node) => node.label)
        .toList();
    expect(
      labels,
      isNot(contains(MobileScannerErrorCode.permissionDenied.message)),
    );
    expect(
      labels,
      containsAllInOrder([
        l10nEn.scanProductLabel,
        l10nEn.scannerCameraDeniedTitle,
        l10nEn.scannerCameraDeniedHint,
        l10nEn.scannerOpenSettingsButton,
        l10nEn.scannerManualEntryButton,
      ]),
    );
  });

  testWidgets('fits 320x568 at 200% text', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openScanner(tester);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(settingsButton());
    await tester.tap(settingsButton());
    await tester.pumpAndSettle();
    expect(opened, 1);
  });
}

class _FakeSearch extends Fake implements SearchProductByBarcodeUseCase {}

class _FakeGetConfig extends Fake implements GetConfigUsecase {}
