import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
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
  late List<Object?> handedBack;

  setUp(() {
    search = _SlowSearch();
    handedBack = [];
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
      navigatorKey.currentState!
          .push(
            MaterialPageRoute<Object?>(
              settings: RouteSettings(arguments: arguments),
              builder: (_) => const ScannerScreen(),
            ),
          )
          .then(handedBack.add),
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

  group('behind the manual entry dialog', () {
    final dialog = find.byType(AlertDialog);
    final logging = ScannerScreenArguments(day, IntakeTypeEntity.breakfast);
    final picking = ScannerScreenArguments.pick();
    const product = Barcode(
      rawValue: '4006381333931',
      type: BarcodeType.product,
    );

    /// Opens the scanner and the dialog, and returns what the camera calls.
    Future<void Function(Barcode)> openDialog(
      WidgetTester tester,
      ScannerScreenArguments arguments,
    ) async {
      await openScanner(tester, arguments);
      final onDetect = tester
          .widget<MobileScanner>(find.byType(MobileScanner))
          .onDetect!;
      await tester.tap(find.text(l10nEn.scannerManualEntryButton));
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      return (barcode) => onDetect(BarcodeCapture(barcodes: [barcode]));
    }

    Future<void> expectBackLeadsBelow(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('screen below'), findsOneWidget);
    }

    testWidgets('logging: the product replaces the scanner', (tester) async {
      final detect = await openDialog(tester, logging);
      detect(product);
      await tester.pump();
      search.finish();
      await tester.pumpAndSettle();

      expect(
        find.text('opened ${NavigationOptions.mealDetailRoute}'),
        findsOneWidget,
      );
      expect(dialog, findsNothing);
      expect(find.byType(ScannerScreen, skipOffstage: false), findsNothing);
      await expectBackLeadsBelow(tester);
    });

    testWidgets('picking an ingredient: the product is handed back', (
      tester,
    ) async {
      final detect = await openDialog(tester, picking);
      detect(product);
      await tester.pump();
      search.finish();
      await tester.pumpAndSettle();

      expect(handedBack, [isA<MealEntity>()]);
      expect(dialog, findsNothing);
      expect(find.text('screen below'), findsOneWidget);
    });

    // The parsers also take the plain JSON inside a share code.
    final sharedCodes = {
      NavigationOptions.importMealScannerRoute: '[2, [], [], []]',
      NavigationOptions.importActivityScannerRoute: const SharedActivityPayload(
        version: 1,
        items: [SharedActivityItem(code: '12150', duration: 30)],
      ).toJsonString(),
      NavigationOptions.importRecipeScannerRoute:
          '[1, "Bread", null, 4, 200, [250, 50, 1, 8, 1, 0, 3], []]',
    };
    for (final MapEntry(key: route, value: code) in sharedCodes.entries) {
      testWidgets('a shared code replaces the scanner with $route', (
        tester,
      ) async {
        final detect = await openDialog(tester, logging);
        detect(Barcode(rawValue: code));
        await tester.pumpAndSettle();

        expect(find.text('opened $route'), findsOneWidget);
        expect(dialog, findsNothing);
        expect(find.byType(ScannerScreen, skipOffstage: false), findsNothing);
        await expectBackLeadsBelow(tester);
      });
    }

    for (final MapEntry(key: name, value: arguments) in {
      'logging': logging,
      'picking an ingredient': picking,
    }.entries) {
      final isPicking = arguments.pickMode;

      void expectOneProduct() {
        expect(dialog, findsNothing);
        expect(find.byType(ScannerScreen, skipOffstage: false), findsNothing);
        if (isPicking) {
          expect(handedBack, [isA<MealEntity>()]);
          expect(find.text('screen below'), findsOneWidget);
        } else {
          expect(
            find.text('opened ${NavigationOptions.mealDetailRoute}'),
            findsOneWidget,
          );
        }
      }

      testWidgets('$name: submitting just before the product arrives', (
        tester,
      ) async {
        final detect = await openDialog(tester, arguments);
        await tester.enterText(find.byType(TextField), '4006381333931');
        detect(product);
        await tester.pump();
        // No frame in between: the dialog is popped, but still on screen.
        await tester.tap(find.text(l10nEn.scannerManualEntrySubmit));
        search.finishAll();
        await tester.pumpAndSettle();

        expectOneProduct();
        if (!isPicking) await expectBackLeadsBelow(tester);
      });

      testWidgets('$name: submitting just after the product arrived', (
        tester,
      ) async {
        final detect = await openDialog(tester, arguments);
        await tester.enterText(find.byType(TextField), '4006381333931');
        detect(product);
        await tester.pump();
        search.finish();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        // The dialog is fading out by now.
        expect(dialog, findsOneWidget);
        await tester.tap(
          find.text(l10nEn.scannerManualEntrySubmit),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();

        expectOneProduct();
        if (!isPicking) await expectBackLeadsBelow(tester);
      });

      testWidgets('$name: Back during the lookup closes only the dialog', (
        tester,
      ) async {
        final detect = await openDialog(tester, arguments);
        detect(product);
        await tester.pump();
        await goBack(tester);
        search.finish();
        await tester.pumpAndSettle();

        expectOneProduct();
        if (!isPicking) await expectBackLeadsBelow(tester);
      });

      testWidgets('$name: Back twice during the lookup leaves the scanner', (
        tester,
      ) async {
        final detect = await openDialog(tester, arguments);
        detect(product);
        await tester.pump();
        await goBack(tester);
        await goBack(tester);
        search.finish();
        await tester.pumpAndSettle();

        expect(find.text('screen below'), findsOneWidget);
        expect(scanner, findsNothing);
        expect(handedBack, [null]);
      });
    }

    testWidgets('a lookup that fails leaves the dialog open', (tester) async {
      final detect = await openDialog(tester, logging);
      detect(product);
      await tester.pump();
      search.fail();
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);

      await tester.tap(find.text(l10nEn.scannerManualEntryCancel));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.errorFetchingProductData), findsOneWidget);
    });
  });
}

/// Every lookup waits until the test ends it.
class _SlowSearch extends Fake implements SearchProductByBarcodeUseCase {
  late Completer<MealEntity> _lookup;
  final _lookups = <Completer<MealEntity>>[];

  @override
  Future<MealEntity> searchProductByBarcode(String barcode) {
    // Made here, not in a field: one made in setUp would belong to the zone
    // outside the test's fake clock and never complete inside it.
    _lookup = Completer<MealEntity>();
    _lookups.add(_lookup);
    return _lookup.future;
  }

  void finish() => _lookup.complete(MealEntity.empty());

  void finishAll() {
    for (final lookup in _lookups) {
      lookup.complete(MealEntity.empty());
    }
  }

  void fail() => _lookup.completeError(StateError('offline'));
}

class _FakeGetConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}
