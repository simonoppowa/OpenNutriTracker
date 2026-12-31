import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

/// Back while a custom meal is being stored leaves the editor, which stays
/// mounted while it slides out. The save then has to leave the screens below
/// it alone: no second pop, and no detail page for a food the user left.
void main() {
  late _SlowCustomMeals meals;

  setUp(() {
    meals = _SlowCustomMeals();
    locator.registerFactory<EditMealBloc>(
      () => EditMealBloc(
        _FakeGetConfig(),
        meals,
        _FakeConfigRepository(),
        _FakeFavourites(),
        _FakeIntakes(),
      ),
    );
  });

  tearDown(() async => locator.reset());

  final saveButton = find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel);
  final editor = find.byType(EditMealScreen);
  final addMeal = find.text('${NavigationOptions.addMealRoute}-stub');
  final mealDetail = find.text('${NavigationOptions.mealDetailRoute}-stub');

  /// Opens the editor over the main and add-meal screens.
  Future<void> openEditor(WidgetTester tester, {required bool editOnly}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Route<void> routeFor(RouteSettings settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => settings.name == NavigationOptions.editMealRoute
          ? const EditMealScreen()
          : Scaffold(body: Text('${settings.name}-stub')),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          onGenerateInitialRoutes: (_) => [
            routeFor(const RouteSettings(name: NavigationOptions.mainRoute)),
            routeFor(const RouteSettings(name: NavigationOptions.addMealRoute)),
            routeFor(
              RouteSettings(
                name: NavigationOptions.editMealRoute,
                arguments: EditMealScreenArguments(
                  DateTime(2026, 10, 18),
                  _oats,
                  IntakeTypeEntity.breakfast,
                  false,
                  editOnly: editOnly,
                ),
              ),
            ),
          ],
          onGenerateRoute: routeFor,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> goBack(WidgetTester tester, Finder leaving) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    // Still sliding out, so still mounted.
    expect(leaving, findsOneWidget);
  }

  for (final editOnly in [true, false]) {
    group(editOnly ? 'editing a saved meal' : 'logging a custom meal', () {
      Future<void> startSave(WidgetTester tester) async {
        await openEditor(tester, editOnly: editOnly);
        await tester.tap(saveButton);
        await tester.pump();
        expect(meals.saved, ['Oats']);
      }

      testWidgets('Back during the save closes only the editor', (
        tester,
      ) async {
        await startSave(tester);
        await goBack(tester, editor);
        meals.finish();
        await tester.pumpAndSettle();

        expect(addMeal, findsOneWidget);
        expect(editor, findsNothing);
        expect(find.text(l10nEn.errorMealSave), findsNothing);
      });

      testWidgets('Back and then a failed save closes only it and says so', (
        tester,
      ) async {
        await startSave(tester);
        await goBack(tester, editor);
        meals.fail();
        await tester.pumpAndSettle();

        expect(addMeal, findsOneWidget);
        expect(editor, findsNothing);
        expect(find.text(l10nEn.errorMealSave), findsOneWidget);
      });

      testWidgets('without Back the save moves on as before', (tester) async {
        await startSave(tester);
        meals.finish();
        await tester.pumpAndSettle();

        expect(editor, findsNothing);
        expect(editOnly ? addMeal : mealDetail, findsOneWidget);
      });

      testWidgets('a failed save keeps the editor open', (tester) async {
        await startSave(tester);
        meals.fail();
        await tester.pumpAndSettle();

        expect(editor, findsOneWidget);
        expect(find.text(l10nEn.errorMealSave), findsOneWidget);
      });
    });
  }

  group('barcode camera', () {
    const capture = BarcodeCapture(
      barcodes: [Barcode(rawValue: '4006381333931')],
    );
    final camera = find.byType(MobileScanner);

    Future<void> openCamera(WidgetTester tester) async {
      await openEditor(tester, editOnly: true);
      await tester.tap(find.byTooltip(l10nEn.customMealBarcodeScanButton));
      await tester.pumpAndSettle();
    }

    testWidgets('a barcode seen after Back leaves the editor open', (
      tester,
    ) async {
      await openCamera(tester);
      final onDetect = tester.widget<MobileScanner>(camera).onDetect!;
      await goBack(tester, camera);
      onDetect(capture);
      await tester.pumpAndSettle();

      expect(camera, findsNothing);
      expect(editor, findsOneWidget);
      expect(find.text('4006381333931'), findsNothing);
    });

    testWidgets('a barcode seen before lands in the field', (tester) async {
      await openCamera(tester);
      tester.widget<MobileScanner>(camera).onDetect!(capture);
      await tester.pumpAndSettle();

      expect(editor, findsOneWidget);
      expect(find.text('4006381333931'), findsOneWidget);
    });
  });
}

final _oats = MealEntity(
  code: 'uuid-oats',
  name: 'Oats',
  url: null,
  mealQuantity: '100',
  mealUnit: 'gml',
  servingQuantity: 100,
  servingUnit: 'gml',
  servingSize: '',
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 370,
    carbohydrates100: 60,
    fat100: 7,
    proteins100: 13,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

/// Every save waits until the test ends it.
class _SlowCustomMeals extends Fake implements CustomMealDataSource {
  final saved = <String?>[];
  late Completer<void> _save;

  @override
  List<MealDBO> getAllCustomMeals() => [MealDBO.fromMealEntity(_oats)];

  @override
  Future<void> saveCustomMeal(MealDBO mealDBO, {MealDBO? previous}) {
    saved.add(mealDBO.name);
    // Made here, not in a field: one made in setUp would belong to the zone
    // outside the test's fake clock and never complete inside it.
    _save = Completer<void>();
    return _save.future;
  }

  void finish() => _save.complete();

  void fail() => _save.completeError(StateError('box is closed'));
}

class _FakeIntakes extends Fake implements IntakeRepository {
  @override
  Future<int> moveCustomMealInEveryProfile({
    required String fromMealKey,
    required MealDBO toMeal,
  }) async => 0;
}

class _FakeFavourites extends Fake implements FavouriteMealRepository {
  @override
  Future<void> moveFavourite(MealEntity previous, MealEntity updated) async {}
}

class _FakeGetConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _FakeConfigRepository extends Fake implements ConfigRepository {
  @override
  Future<String?> getCustomMealFormMode() async =>
      CustomMealFormMode.simple.name;
}
