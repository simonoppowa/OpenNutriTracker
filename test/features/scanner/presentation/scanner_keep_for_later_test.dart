import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/scanner/data/product_not_found_exception.dart';
import 'package:opennutritracker/features/scanner/presentation/scanner_bloc.dart';
import 'package:opennutritracker/features/scanner/presentation/widgets/keep_for_later_panel.dart';
import 'package:opennutritracker/features/scanner/presentation/widgets/scanner_loading_view.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_kept_barcodes.dart';
import '../../../helpers/test_l10n.dart';

/// #1692: what the scanner offers when a barcode cannot be looked up now.
void main() {
  const barcode = '4006381333931';
  final day = DateTime(2026, 12, 24, 23, 50);
  final getIt = GetIt.instance;
  late FakeKeptBarcodeRepository kept;
  late FakeBarcodeSearch search;

  MealDetailScreenArguments? opened;

  setUp(() {
    opened = null;
    kept = FakeKeptBarcodeRepository();
    search = FakeBarcodeSearch();
    getIt.registerSingleton<KeptBarcodeRepository>(kept);
  });

  tearDown(() => getIt.reset());

  Future<void> scan(
    WidgetTester tester,
    Object answer, {
    bool pick = false,
    bool imperial = false,
  }) async {
    search.answers[barcode] = answer;
    getIt.registerFactory<ScannerBloc>(
      () => ScannerBloc(search, FakeGetConfig(imperial: imperial)),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        onGenerateRoute: (settings) =>
            settings.name == NavigationOptions.mealDetailRoute
            ? MaterialPageRoute(
                builder: (_) {
                  opened = settings.arguments as MealDetailScreenArguments;
                  return const Scaffold(body: Text('meal-detail'));
                },
              )
            : null,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  settings: RouteSettings(
                    arguments: pick
                        ? ScannerScreenArguments.pick(initialBarcode: barcode)
                        : ScannerScreenArguments(
                            day,
                            IntakeTypeEntity.dinner,
                            initialBarcode: barcode,
                          ),
                  ),
                  builder: (_) => const ScannerScreen(),
                ),
              ),
              child: const Text('scan'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('scan'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  final keepButton = find.text(l10nEn.keepForLaterButton);

  testWidgets('offline, the barcode is kept with its day, meal and amount', (
    tester,
  ) async {
    await scan(tester, const SocketException('Failed host lookup'));
    expect(find.text(l10nEn.scannerOfflineLabel), findsOneWidget);
    expect(find.text(l10nEn.keepForLaterOfflineHint), findsOneWidget);
    expect(find.text(l10nEn.retryLabel), findsOneWidget);

    await tester.enterText(find.byType(TextField), '150,5');
    await tester.tap(keepButton);
    await tester.pumpAndSettle();

    final row = kept.getAll().single;
    expect(row.barcode, barcode);
    expect(row.day, day);
    expect(row.intakeType, IntakeTypeEntity.dinner);
    expect(row.amount, 150.5);
    expect(row.amountInOunces, isFalse);
    expect(find.byType(ScannerScreen), findsNothing);
    expect(find.text(l10nEn.keepForLaterSaved), findsOneWidget);
  });

  testWidgets('the amount can be left out, and is in ounces for imperial', (
    tester,
  ) async {
    await scan(tester, TimeoutException('60 s'), imperial: true);
    expect(find.text(l10nEn.ozUnit), findsOneWidget);

    await tester.tap(keepButton);
    await tester.pumpAndSettle();

    expect(kept.getAll().single.amount, isNull);
  });

  testWidgets('not found makes the offer in other words', (tester) async {
    await scan(tester, ProductNotFoundException());

    expect(find.text(l10nEn.errorProductNotFound), findsOneWidget);
    expect(find.text(l10nEn.keepForLaterNotFoundHint), findsOneWidget);
    expect(find.text(l10nEn.keepForLaterOfflineHint), findsNothing);
    expect(keepButton, findsOneWidget);
  });

  testWidgets('a server error offers only the retry', (tester) async {
    await scan(tester, Exception('OFF HTTP 503'));

    expect(find.text(l10nEn.errorFetchingProductData), findsOneWidget);
    expect(find.text(l10nEn.retryLabel), findsOneWidget);
    expect(keepButton, findsNothing);
  });

  testWidgets('a recipe ingredient scan makes no offer', (tester) async {
    await scan(tester, const SocketException('offline'), pick: true);

    expect(find.text(l10nEn.scannerOfflineLabel), findsOneWidget);
    expect(keepButton, findsNothing);
  });

  testWidgets('a wrong amount is refused and nothing is kept', (tester) async {
    await scan(tester, const SocketException('offline'));

    // The field takes only digits and one separator (#1604), so the last four
    // leave what was there before in it.
    for (final (text, held) in [
      ('0', '0'),
      ('.', '.'),
      ('10001', '10001'),
      ('abc', '10001'),
      ('-5', '10001'),
      ('NaN', '10001'),
      ('1.2.3', '10001'),
    ]) {
      expect(KeepForLaterPanel.parseAmount(text), isNull, reason: text);
      await tester.enterText(find.byType(TextField), text);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, held, reason: text);
      await tester.tap(keepButton);
      await tester.pump();
      expect(
        find.text(l10nEn.keepForLaterAmountInvalid),
        findsOneWidget,
        reason: text,
      );
    }
    expect(kept.getAll(), isEmpty);
  });

  testWidgets('a double tap keeps the barcode once', (tester) async {
    await scan(tester, const SocketException('offline'));
    kept.gate = Completer<void>();

    await tester.tap(keepButton);
    await tester.tap(keepButton);
    kept.gate!.complete();
    await tester.pumpAndSettle();

    expect(kept.getAll(), hasLength(1));
  });

  testWidgets('a failed write says so and can be tried again', (tester) async {
    await scan(tester, const SocketException('offline'));
    kept.fails = true;
    await tester.tap(keepButton);
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.keepForLaterFailed), findsOneWidget);
    expect(find.byType(ScannerScreen), findsOneWidget);

    kept.fails = false;
    await tester.tap(keepButton);
    await tester.pumpAndSettle();
    expect(kept.getAll(), hasLength(1));
  });

  group('a connection that is there but barely', () {
    testWidgets('makes the offer while the lookup still runs, and its late '
        'answer opens nothing', (tester) async {
      final answer = Completer<MealEntity>();
      await scan(tester, answer.future);
      expect(keepButton, findsNothing);

      await tester.pump(ScannerLoadingView.offerAfter);
      expect(find.text(l10nEn.keepForLaterSlowHint), findsOneWidget);

      kept.gate = Completer<void>();
      await tester.tap(keepButton);
      await tester.pump();
      answer.complete(offProduct(barcode));
      await tester.pump();
      kept.gate!.complete();
      await tester.pumpAndSettle();

      expect(kept.getAll(), hasLength(1));
      expect(find.text('meal-detail'), findsNothing);
      expect(find.text('scan'), findsOneWidget);
    });

    testWidgets('uses the late answer when the write fails', (tester) async {
      final answer = Completer<MealEntity>();
      await scan(tester, answer.future);
      await tester.pump(ScannerLoadingView.offerAfter);

      kept
        ..fails = true
        ..gate = Completer<void>();
      await tester.tap(keepButton);
      answer.complete(offProduct(barcode));
      await tester.pump();
      kept.gate!.complete();
      await tester.pumpAndSettle();

      expect(find.text('meal-detail'), findsOneWidget);
    });

    for (final (typed, imperial, expected) in [
      ('150', false, (value: 150.0, inOunces: false)),
      ('5', true, (value: 5.0, inOunces: true)),
      ('0', false, null),
      ('', false, null),
    ]) {
      testWidgets('hands the amount "$typed" to the detail screen when the '
          'lookup then succeeds (imperial: $imperial)', (tester) async {
        final answer = Completer<MealEntity>();
        await scan(tester, answer.future, imperial: imperial);
        await tester.pump(ScannerLoadingView.offerAfter);
        await tester.enterText(find.byType(TextField), typed);

        answer.complete(offProduct(barcode));
        await tester.pumpAndSettle();

        expect(opened!.typedAmount, expected);
        expect(opened!.keptBarcode, isNull);
        expect(kept.getAll(), isEmpty);
      });
    }

    testWidgets('keeps a typed amount when the lookup then fails', (
      tester,
    ) async {
      final answer = Completer<MealEntity>();
      await scan(tester, answer.future);
      await tester.pump(ScannerLoadingView.offerAfter);
      await tester.enterText(find.byType(TextField), '80');

      answer.completeError(TimeoutException('60 s'));
      await tester.pump();
      await tester.pump();
      expect(find.text(l10nEn.scannerOfflineLabel), findsOneWidget);
      await tester.tap(keepButton);
      await tester.pumpAndSettle();

      expect(kept.getAll().single.amount, 80);
    });
  });
}
