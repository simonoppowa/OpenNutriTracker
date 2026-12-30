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
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/scanner/data/product_not_found_exception.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/features/scanner/presentation/scanner_bloc.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/test_l10n.dart';

const _seen = '4006381333931';
const _typed = '036000291452';

/// The camera keeps looking behind the manual entry dialog, so a code can be
/// typed while the lookup of the one it saw is still running. Only the code
/// asked for last may open a product.
void main() {
  late _SlowSearch search;
  late List<String?> opened;

  setUp(() {
    search = _SlowSearch();
    opened = [];
    locator.registerFactory<ScannerBloc>(
      () => ScannerBloc(search, _FakeGetConfig()),
    );
  });

  tearDown(() async => locator.reset());

  final submit = find.text(l10nEn.scannerManualEntrySubmit);
  final notFound = find.text(l10nEn.errorProductNotFound);

  Future<void> settle(WidgetTester tester) async {
    // Not pumpAndSettle: the progress circle never settles.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void Function(BarcodeCapture)> openScanner(
    WidgetTester tester, {
    bool pick = false,
  }) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: const Scaffold(body: Text('screen below')),
        onGenerateRoute: (settings) {
          final arguments = settings.arguments! as MealDetailScreenArguments;
          opened.add(arguments.mealEntity.name);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('product')),
          );
        },
      ),
    );
    final arguments = pick
        ? ScannerScreenArguments.pick()
        : ScannerScreenArguments(
            DateTime(2026, 5, 21),
            IntakeTypeEntity.breakfast,
          );
    unawaited(
      navigatorKey.currentState!
          .push(
            MaterialPageRoute<Object?>(
              settings: RouteSettings(arguments: arguments),
              builder: (_) => const ScannerScreen(),
            ),
          )
          .then((picked) {
            if (picked is MealEntity) opened.add(picked.name);
          }),
    );
    await settle(tester);
    return tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!;
  }

  BarcodeCapture capture(String code) => BarcodeCapture(
    barcodes: [Barcode(rawValue: code, type: BarcodeType.product)],
  );

  /// Opens the dialog, lets the camera see [_seen] behind it, then submits
  /// [_typed].
  Future<void> typeDuringLookup(
    WidgetTester tester, {
    bool pick = false,
  }) async {
    final onDetect = await openScanner(tester, pick: pick);
    await tester.tap(find.text(l10nEn.scannerManualEntryButton));
    await settle(tester);
    onDetect(capture(_seen));
    await settle(tester);
    await tester.enterText(find.byType(TextField), _typed);
    await tester.tap(submit);
    await settle(tester);
    expect(search.asked, [_seen, _typed]);
  }

  for (final pick in [false, true]) {
    group(pick ? 'picking an ingredient:' : 'logging:', () {
      testWidgets('the typed code wins when the camera answers first', (
        tester,
      ) async {
        await typeDuringLookup(tester, pick: pick);
        search.finish(_seen);
        await settle(tester);
        expect(opened, isEmpty);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        search.finish(_typed);
        await settle(tester);
        expect(opened, [_typed]);
      });

      testWidgets('and when the camera answers last', (tester) async {
        await typeDuringLookup(tester, pick: pick);
        search.finish(_typed);
        await settle(tester);
        search.finish(_seen);
        await settle(tester);

        expect(opened, [_typed]);
      });
    });
  }

  testWidgets('an unknown code from the camera shows no error meanwhile', (
    tester,
  ) async {
    await typeDuringLookup(tester);
    search.fail(_seen, ProductNotFoundException());
    await settle(tester);
    expect(notFound, findsNothing);

    search.finish(_typed);
    await settle(tester);
    expect(opened, [_typed]);
  });

  testWidgets('an unknown typed code is not covered by the camera product', (
    tester,
  ) async {
    await typeDuringLookup(tester);
    search.fail(_typed, ProductNotFoundException());
    await settle(tester);
    expect(notFound, findsOneWidget);

    search.finish(_seen);
    await settle(tester);
    expect(opened, isEmpty);
    expect(notFound, findsOneWidget);
  });

  testWidgets('the camera does not replace a typed code', (tester) async {
    final onDetect = await openScanner(tester);
    await tester.tap(find.text(l10nEn.scannerManualEntryButton));
    await settle(tester);
    await tester.enterText(find.byType(TextField), _typed);
    await tester.tap(submit);
    await tester.pump();
    onDetect(capture(_seen));
    await settle(tester);
    expect(search.asked, [_typed]);

    search.finish(_typed);
    await settle(tester);
    expect(opened, [_typed]);
  });

  testWidgets('not found, then a second code opens the second', (tester) async {
    final onDetect = await openScanner(tester);
    await tester.tap(find.text(l10nEn.scannerManualEntryButton));
    await settle(tester);
    onDetect(capture(_seen));
    await settle(tester);
    search.fail(_seen, ProductNotFoundException());
    await settle(tester);
    expect(notFound, findsOneWidget);

    // The page behind the dialog has a field too, the amount to keep.
    await tester.enterText(find.byType(TextField).last, _typed);
    await tester.tap(submit);
    await settle(tester);
    expect(notFound, findsNothing);
    search.finish(_typed);
    await settle(tester);
    expect(opened, [_typed]);
  });

  testWidgets('Back during both lookups opens nothing', (tester) async {
    await typeDuringLookup(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    search
      ..finish(_seen)
      ..finish(_typed);
    await settle(tester);

    expect(opened, isEmpty);
    expect(find.text('screen below'), findsOneWidget);
    expect(find.byType(ScannerScreen), findsNothing);
  });

  test('a slow settings read does not let the older product through', () async {
    final config = _SlowConfig();
    final bloc = ScannerBloc(search, config);
    addTearDown(bloc.close);
    final products = <String?>[];
    bloc.stream.listen((state) {
      if (state is ScannerLoadedState) products.add(state.product.name);
    });

    bloc.add(const ScannerLoadProductEvent(barcode: _seen));
    await pumpEventQueue();
    search.finish(_seen);
    await pumpEventQueue();
    bloc.add(const ScannerLoadProductEvent(barcode: _typed));
    await pumpEventQueue();
    search.finish(_typed);
    await pumpEventQueue();
    config.finish();
    await pumpEventQueue();

    expect(products, [_typed]);
  });
}

/// Every lookup waits until the test ends it. A product is named by its code.
class _SlowSearch extends Fake implements SearchProductByBarcodeUseCase {
  final asked = <String>[];
  final _lookups = <String, Completer<MealEntity>>{};

  @override
  Future<MealEntity> searchProductByBarcode(String barcode) {
    asked.add(barcode);
    return (_lookups[barcode] = Completer<MealEntity>()).future;
  }

  void finish(String barcode) =>
      _lookups[barcode]!.complete(MealEntity.empty().withName(barcode));

  void fail(String barcode, Object error) =>
      _lookups[barcode]!.completeError(error);
}

const _config = ConfigEntity(true, true, false, AppThemeEntity.system);

class _FakeGetConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async => _config;
}

class _SlowConfig extends Fake implements GetConfigUsecase {
  final _read = Completer<ConfigEntity>();
  var _reads = 0;

  /// The units for the loading screen come at once, the one after the first
  /// lookup only with [finish].
  @override
  Future<ConfigEntity> getConfig() async =>
      ++_reads == 2 ? await _read.future : _config;

  void finish() => _read.complete(_config);
}
