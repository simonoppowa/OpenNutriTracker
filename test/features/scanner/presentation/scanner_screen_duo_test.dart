import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/vertical_bar.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/features/scanner/presentation/scanner_bloc.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/book_pose_harness.dart';

/// The barcode scanner on iPhone Duo: its camera actions in the strip, and
/// in the book pose its own controls and messages off the fold.
void main() {
  final getIt = GetIt.instance;
  late _FakeSearchUseCase search;

  setUp(() async {
    search = _FakeSearchUseCase();
    if (getIt.isRegistered<ScannerBloc>()) {
      await getIt.unregister<ScannerBloc>();
    }
    getIt.registerFactory<ScannerBloc>(
      () => ScannerBloc(search, _FakeGetConfigUsecase()),
    );
    // No camera in a widget test: every call to the plugin answers null,
    // which mobile_scanner reports as a camera it may not use.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in _scannerChannels) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (_) async => null,
      );
    }
  });

  tearDown(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in _scannerChannels) {
      messenger.setMockMethodCallHandler(MethodChannel(name), null);
    }
    if (getIt.isRegistered<ScannerBloc>()) {
      await getIt.unregister<ScannerBloc>();
    }
  });

  testWidgets('puts Back and the camera actions in the strip, in order', (
    tester,
  ) async {
    await _pumpScanner(tester, ScannerScreenArguments(_day, _breakfast));

    final back = find.byType(BackButton);
    final torch = find.byIcon(Icons.flash_off_rounded);
    final flip = find.byIcon(Icons.flip_camera_android_rounded);
    final lock = _byId('scanner-orientation-lock');
    for (final finder in [back, torch, flip, lock]) {
      expect(finder, findsOneWidget);
      expect(inBookStrip(tester, finder), isTrue, reason: '$finder');
    }
    final tops = [
      for (final finder in [back, torch, flip, lock])
        tester.getRect(finder).top,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    // The title stays in the horizontal bar.
    expect(
      tester.getRect(find.text('Scan Product')).right,
      lessThanOrEqualTo(bookStripLeft),
    );
  });

  testWidgets(
    'book pose: the preview spans the page, controls avoid the fold',
    (tester) async {
      await _pumpScanner(tester, ScannerScreenArguments(_day, _breakfast));

      // The preview (here its error state) spans the whole page.
      expect(tester.getRect(find.byType(MobileScanner)).width, bookStripLeft);
      // The manual-entry button sits in the trailing column, the camera's
      // message in the leading one.
      final manual = _byId('scanner-manual-entry-open');
      expect(tester.getRect(manual).left, greaterThanOrEqualTo(bookFold.right));
      expect(
        tester.getRect(find.byIcon(Icons.error)).right,
        lessThanOrEqualTo(bookFold.left),
      );
      expectClearOfFold(tester, find.byType(ScannerScreen));
    },
  );

  testWidgets('book pose: a failed lookup shows its message beside the fold', (
    tester,
  ) async {
    search.fails = true;
    await _pumpScanner(
      tester,
      ScannerScreenArguments(_day, _breakfast, initialBarcode: '4006381333931'),
    );

    expect(find.byIcon(Icons.cloud_off_rounded), findsOneWidget);
    expect(inBookStrip(tester, find.byType(BackButton)), isTrue);
    expect(
      tester.getRect(find.byIcon(Icons.refresh_rounded)).right,
      lessThanOrEqualTo(bookFold.left),
    );
    expectClearOfFold(tester, find.byType(ScannerScreen));
  });

  testWidgets('without a fold the button stays under the preview, centred', (
    tester,
  ) async {
    final layout = await _pumpScanner(
      tester,
      ScannerScreenArguments(_day, _breakfast),
    );
    final scanner = tester.state(find.byType(MobileScanner));

    // Folded shut and turned: the same page, one column.
    layout.value = const DeviceLayout(
      verticalBarSide: VerticalBarSide.right,
      folds: [],
      occlusions: [Rect.fromLTWH(867, 0, 84, 124)],
    );
    await tester.pumpAndSettle();

    // The camera kept running through the change.
    expect(tester.state(find.byType(MobileScanner)), same(scanner));
    final manual = tester.getRect(_byId('scanner-manual-entry-open'));
    expect(manual.center.dx, moreOrLessEquals(bookStripLeft / 2));
  });
}

const _scannerChannels = [
  'dev.steenbakker.mobile_scanner/scanner/method',
  'dev.steenbakker.mobile_scanner/scanner/event',
  'dev.steenbakker.mobile_scanner/scanner/deviceOrientation',
];

final _day = DateTime(2026, 12, 8);
const _breakfast = IntakeTypeEntity.breakfast;

/// [pumpInBookPose], with the route arguments the scanner reads.
Future<ValueNotifier<DeviceLayout>> _pumpScanner(
  WidgetTester tester,
  ScannerScreenArguments arguments,
) async {
  tester.view.physicalSize = const Size(951, 669);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(right: 84, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
  addTearDown(tester.view.reset);
  final layout = ValueNotifier(bookPose);
  addTearDown(layout.dispose);
  final observer = VerticalBarRoutes();
  addTearDown(observer.dispose);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.supportedLocales,
      navigatorObservers: [observer],
      builder: (context, child) => DeviceLayoutScope(
        layout: layout,
        child: VerticalBarHost(routes: observer, child: child!),
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                settings: RouteSettings(arguments: arguments),
                builder: (_) => const ScannerScreen(),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return layout;
}

class _FakeSearchUseCase implements SearchProductByBarcodeUseCase {
  bool fails = false;

  @override
  Future<MealEntity> searchProductByBarcode(String barcode) async =>
      throw fails ? Exception('offline') : UnimplementedError();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetConfigUsecase implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

Finder _byId(String identifier) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.identifier == identifier,
);
