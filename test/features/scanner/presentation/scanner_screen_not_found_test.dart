import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_time.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/scanner/data/product_not_found_exception.dart';
import 'package:opennutritracker/features/scanner/presentation/scanner_bloc.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_scanner_usecases.dart';
import '../../../helpers/test_l10n.dart';

/// Upstream #1696: a scan that finds no product offers next steps instead
/// of a bare retry.
void main() {
  const barcode = '4006381333931';
  final getIt = GetIt.instance;

  Future<void> registerBloc(Object error) async {
    if (getIt.isRegistered<ScannerBloc>()) {
      await getIt.unregister<ScannerBloc>();
    }
    getIt.registerFactory<ScannerBloc>(
      () => ScannerBloc(
        FailingBarcodeSearchUseCase(error),
        FakeGetConfigUsecase(usesImperialFoodUnits: true),
      ),
    );
  }

  tearDown(() async {
    if (getIt.isRegistered<ScannerBloc>()) {
      await getIt.unregister<ScannerBloc>();
    }
  });

  /// Opens the scanner with [args] on top of a home page, and records the
  /// arguments of every edit-meal route it pushes into [editMealArgs].
  Future<void> openScanner(
    WidgetTester tester,
    ScannerScreenArguments args, {
    List<Object?>? editMealArgs,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        onGenerateRoute: (settings) {
          if (settings.name == NavigationOptions.editMealRoute) {
            editMealArgs?.add(settings.arguments);
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const Scaffold(body: Text('edit-meal')),
            );
          }
          return null;
        },
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                // initialBarcode loads straight from didChangeDependencies,
                // so the camera widget never renders.
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    settings: RouteSettings(arguments: args),
                    builder: (_) => const ScannerScreen(),
                  ),
                ),
                child: const Text('open scanner'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open scanner'));
    await tester.pumpAndSettle();
  }

  ScannerScreenArguments loggingArgs() => ScannerScreenArguments(
    DateTime(2026, 5, 21),
    IntakeTypeEntity.lunch,
    initialBarcode: barcode,
  );

  Finder byIdentifier(String id) => find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.identifier == id,
  );

  testWidgets('a not-found barcode offers create custom food and retry', (
    tester,
  ) async {
    await registerBloc(ProductNotFoundException());
    await openScanner(tester, loggingArgs());

    expect(find.text(l10nEn.errorProductNotFound), findsOneWidget);
    expect(find.text(l10nEn.retryLabel), findsOneWidget);
    expect(find.text(l10nEn.noResultsCreateCustomFood), findsOneWidget);
    expect(byIdentifier('scanner-not-found-create-custom-food'), findsOne);
  });

  testWidgets('so does one not looked up because Open Food Facts is off', (
    tester,
  ) async {
    await registerBloc(OffDisabledException());
    await openScanner(tester, loggingArgs());

    expect(find.text(l10nEn.errorProductNotFoundOffDisabled), findsOneWidget);
    expect(find.text(l10nEn.noResultsCreateCustomFood), findsOneWidget);
  });

  testWidgets('a fetch error keeps only the retry', (tester) async {
    await registerBloc(Exception('OFF HTTP 500'));
    await openScanner(tester, loggingArgs());

    expect(find.text(l10nEn.errorFetchingProductData), findsOneWidget);
    expect(find.text(l10nEn.retryLabel), findsOneWidget);
    expect(find.text(l10nEn.noResultsCreateCustomFood), findsNothing);
  });

  testWidgets('create custom food opens the editor with the barcode', (
    tester,
  ) async {
    await registerBloc(ProductNotFoundException());
    final editMealArgs = <Object?>[];
    await openScanner(tester, loggingArgs(), editMealArgs: editMealArgs);

    await tester.tap(find.text(l10nEn.noResultsCreateCustomFood));
    await tester.pumpAndSettle();
    // The same confirmation the add-food screen asks before the editor.
    expect(find.text(l10nEn.createCustomDialogTitle), findsOneWidget);
    await tester.tap(find.text(l10nEn.buttonYesLabel));
    await tester.pumpAndSettle();

    expect(find.text('edit-meal'), findsOneWidget);
    final args = editMealArgs.single as EditMealScreenArguments;
    expect(args.mealEntity.code, barcode);
    expect(args.mealEntity.source, MealSourceEntity.custom);
    expect(args.day, DateTime(2026, 5, 21));
    expect(args.intakeTypeEntity, IntakeTypeEntity.lunch);
    expect(args.usesImperialUnits, isTrue);
    expect(args.editOnly, isFalse);
  });

  testWidgets('the custom food goes to the day picked on the add-food '
      'screen', (tester) async {
    await registerBloc(ProductNotFoundException());
    final logTime = LogTime(DateTime(2026, 5, 19, 20));
    addTearDown(logTime.dispose);
    final editMealArgs = <Object?>[];
    await openScanner(
      tester,
      ScannerScreenArguments(
        DateTime(2026, 5, 21),
        IntakeTypeEntity.lunch,
        initialBarcode: barcode,
        logTime: logTime,
      ),
      editMealArgs: editMealArgs,
    );
    await tester.tap(find.text(l10nEn.noResultsCreateCustomFood));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.buttonYesLabel));
    await tester.pumpAndSettle();

    final args = editMealArgs.single as EditMealScreenArguments;
    expect(args.day, DateTime(2026, 5, 19, 20));
    expect(args.logTime, same(logTime));
  });

  testWidgets('cancelling the confirmation stays on the scanner', (
    tester,
  ) async {
    await registerBloc(ProductNotFoundException());
    final editMealArgs = <Object?>[];
    await openScanner(tester, loggingArgs(), editMealArgs: editMealArgs);

    await tester.tap(find.text(l10nEn.noResultsCreateCustomFood));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();

    expect(editMealArgs, isEmpty);
    expect(find.text(l10nEn.errorProductNotFound), findsOneWidget);
  });

  testWidgets('pick mode offers no custom food on a not-found barcode', (
    tester,
  ) async {
    await registerBloc(ProductNotFoundException());
    await openScanner(
      tester,
      ScannerScreenArguments.pick(initialBarcode: barcode),
    );

    expect(find.text(l10nEn.errorProductNotFound), findsOneWidget);
    expect(find.text(l10nEn.retryLabel), findsOneWidget);
    expect(find.text(l10nEn.noResultsCreateCustomFood), findsNothing);
  });

  test('the editor saves the seeded barcode as the meal code', () {
    // What the next scan matches the saved custom meal on.
    final meal = MealEntity.empty(code: barcode);

    expect(codeAfterEdit(meal, barcode), barcode);
  });
}
