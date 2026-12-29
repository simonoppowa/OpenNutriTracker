import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_activity_payload.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/features/scanner/presentation/scanner_bloc.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/test_l10n.dart';

/// Back while the scanner is looking a product up leaves the scanner, which
/// stays mounted while it slides out. A product that arrives then must not
/// close or replace the screen below it.
void main() {
  late _SlowSearch search;

  setUp(() {
    search = _SlowSearch();
    locator.registerFactory<ScannerBloc>(
      () => ScannerBloc(search, _FakeGetConfig()),
    );
  });

  tearDown(() async => locator.reset());

  final scanner = find.byType(ScannerScreen);

  Future<void> openScanner(
    WidgetTester tester,
    ScannerScreenArguments arguments,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: const Scaffold(body: Text('main screen')),
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => Scaffold(body: Text('opened ${settings.name}')),
        ),
      ),
    );
    unawaited(
      navigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('screen below')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      navigatorKey.currentState!.push(
        MaterialPageRoute<Object?>(
          settings: RouteSettings(arguments: arguments),
          builder: (_) => const ScannerScreen(),
        ),
      ),
    );
    // Not pumpAndSettle: the progress circle never settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> goBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    // Still sliding out, so still mounted.
    expect(scanner, findsOneWidget);
  }

  final day = DateTime(2026, 5, 21);
  final modes = <String, ScannerScreenArguments>{
    'picking an ingredient': ScannerScreenArguments.pick(
      initialBarcode: '4006381333931',
    ),
    'logging': ScannerScreenArguments(
      day,
      IntakeTypeEntity.breakfast,
      initialBarcode: '4006381333931',
    ),
  };
  for (final MapEntry(key: name, value: arguments) in modes.entries) {
    testWidgets('$name: a product found after Back changes nothing', (
      tester,
    ) async {
      await openScanner(tester, arguments);
      await goBack(tester);
      search.finish();
      await tester.pumpAndSettle();

      expect(find.text('screen below'), findsOneWidget);
      expect(scanner, findsNothing);
    });

    testWidgets('$name: nor does a lookup that fails after Back', (
      tester,
    ) async {
      await openScanner(tester, arguments);
      await goBack(tester);
      search.fail();
      await tester.pumpAndSettle();

      expect(find.text('screen below'), findsOneWidget);
      expect(scanner, findsNothing);
    });
  }

  testWidgets('a shared code seen after Back opens no import screen', (
    tester,
  ) async {
    await openScanner(
      tester,
      ScannerScreenArguments(day, IntakeTypeEntity.breakfast),
    );
    final onDetect = tester
        .widget<MobileScanner>(find.byType(MobileScanner))
        .onDetect!;
    await goBack(tester);
    onDetect(
      BarcodeCapture(
        barcodes: [
          Barcode(
            rawValue: const SharedActivityPayload(
              version: 1,
              items: [SharedActivityItem(code: '12150', duration: 30)],
            ).toJsonString(),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('screen below'), findsOneWidget);
    expect(scanner, findsNothing);
  });

  // The camera keeps looking behind the manual entry dialog, so a product can
  // arrive while the scanner is covered but not left.
  testWidgets('a product found behind the manual entry dialog still opens', (
    tester,
  ) async {
    await openScanner(
      tester,
      ScannerScreenArguments(day, IntakeTypeEntity.breakfast),
    );
    final onDetect = tester
        .widget<MobileScanner>(find.byType(MobileScanner))
        .onDetect!;
    await tester.tap(find.text(l10nEn.scannerManualEntryButton));
    await tester.pumpAndSettle();
    onDetect(
      const BarcodeCapture(
        barcodes: [
          Barcode(rawValue: '4006381333931', type: BarcodeType.product),
        ],
      ),
    );
    await tester.pump();
    search.finish();
    await tester.pumpAndSettle();

    expect(find.textContaining('opened '), findsOneWidget);
  });
}

/// Every lookup waits until the test ends it.
class _SlowSearch extends Fake implements SearchProductByBarcodeUseCase {
  late Completer<MealEntity> _lookup;

  @override
  Future<MealEntity> searchProductByBarcode(String barcode) {
    // Made here, not in a field: one made in setUp would belong to the zone
    // outside the test's fake clock and never complete inside it.
    _lookup = Completer<MealEntity>();
    return _lookup.future;
  }

  void finish() => _lookup.complete(MealEntity.empty());

  void fail() => _lookup.completeError(StateError('offline'));
}

class _FakeGetConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}
