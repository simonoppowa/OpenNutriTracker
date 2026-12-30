import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_activity_payload.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_meal_payload.dart';
import 'package:opennutritracker/features/home/presentation/screens/import_activity_scanner_screen.dart';
import 'package:opennutritracker/features/home/presentation/screens/import_meal_scanner_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/domain/entity/shared_recipe_payload.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/import_recipe_scanner_screen.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../fixture/physical_activity_entity_fixtures.dart';
import '../../../fixture/user_entity_fixtures.dart';
import '../../../helpers/fake_reload_blocs.dart';
import '../../../helpers/test_l10n.dart';

/// The camera keeps running behind the "paste code" dialog of the import
/// screens. A code it sees there must not open a second dialog on top, and
/// scanning has to work again once the dialog is closed. After Back it runs
/// until the screen has slid out, and must not open one over the screen below.
void main() {
  late _FakeCamera camera;
  late List<String> stored;

  setUp(() {
    final realCamera = MobileScannerPlatform.instance;
    camera = _FakeCamera();
    MobileScannerPlatform.instance = camera;
    MobileScannerController.resetPlatformSessionOwner();
    addTearDown(() => MobileScannerPlatform.instance = realCamera);

    stored = [];
    ReloadRecorder()
      ..register()
      ..registerHome();
    locator
      ..registerSingleton<ActivityDetailBloc>(_FakeActivityBloc(stored))
      ..registerSingleton<GetPhysicalActivityUsecase>(_FakeGetActivities())
      ..registerSingleton<GetUserUsecase>(_FakeGetUser())
      ..registerSingleton<SaveRecipeUseCase>(_FakeSaveRecipe(stored))
      ..registerSingleton<RecipesBloc>(_FakeRecipesBloc())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc(stored))
      ..registerSingleton<CustomMealDataSource>(_FakeCustomMeals())
      ..registerSingleton<CustomMealsBloc>(_FakeCustomMealsBloc())
      ..registerSingleton<SearchProductByBarcodeUseCase>(_FakeSearch())
      ..registerSingleton<GetConfigUsecase>(_FakeGetConfig());
  });

  tearDown(() async => locator.reset());

  final screens = <String, _Screen>{
    'activity': _Screen(
      const ImportActivityScannerScreen(),
      code: SharedActivityPayload(
        version: 1,
        items: [
          SharedActivityItem(
            code: PhysicalActivityFixtures.vigorousRunning.code,
            duration: 30,
          ),
        ],
      ).toJsonString(),
      submitLabel: l10nEn.importActivityLabel,
      confirmTitle: l10nEn.importActivityConfirmTitle(1),
      confirmLabel: l10nEn.dialogOKLabel,
      errorLabel: l10nEn.importMealErrorLabel,
    ),
    'recipe': _Screen(
      const ImportRecipeScannerScreen(),
      code: SharedRecipePayload.fromRecipe(
        RecipeEntity(
          id: 'r',
          name: 'Chicken curry',
          description: null,
          ingredients: const [],
          totalWeightG: 800,
          aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          servingsCount: 4,
        ),
      ).toJsonString(),
      submitLabel: l10nEn.importRecipeLabel,
      confirmTitle: 'Chicken curry',
      confirmLabel: l10nEn.dialogOKLabel,
      errorLabel: l10nEn.importRecipeErrorLabel,
    ),
    'meal': _Screen(
      const ImportMealScannerScreen(),
      arguments: ImportMealScannerArguments(
        IntakeTypeEntity.breakfast,
        AddMealType.breakfastType,
        DateTime(2026, 5, 21),
      ),
      code: _sharedMeal.toJsonString(),
      submitLabel: l10nEn.sharedMealParseLabel,
      confirmTitle: l10nEn.importMealConfirmTitle(1),
      confirmLabel: l10nEn.importAction,
      errorLabel: l10nEn.sharedMealInvalidCodeLabel,
      // This dialog checks the code itself and stays open.
      closesOnInvalidCode: false,
    ),
  };

  for (final MapEntry(key: name, value: screen) in screens.entries) {
    group('$name import', () {
      final dialog = find.byType(AlertDialog);
      final pasteDialog = find.widgetWithText(
        AlertDialog,
        l10nEn.pasteCodeLabel,
      );
      final confirmDialog = find.widgetWithText(
        AlertDialog,
        screen.confirmTitle,
      );
      final pasteButton = find.byTooltip(l10nEn.pasteCodeLabel);

      Future<void> open(WidgetTester tester) async {
        final navigatorKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          ChangeNotifierProvider<EnergyUnitProvider>(
            create: (_) => EnergyUnitProvider(),
            child: MaterialApp(
              navigatorKey: navigatorKey,
              localizationsDelegates: S.localizationsDelegates,
              supportedLocales: S.supportedLocales,
              home: const Scaffold(body: Text('screen below')),
            ),
          ),
        );
        unawaited(
          navigatorKey.currentState!.push(
            MaterialPageRoute<void>(
              settings: RouteSettings(arguments: screen.arguments),
              builder: (_) => screen.widget,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> openPasteDialog(WidgetTester tester) async {
        await open(tester);
        await tester.tap(pasteButton);
        await tester.pumpAndSettle();
        expect(pasteDialog, findsOneWidget);
      }

      Future<void> see(WidgetTester tester) async {
        camera.see(screen.code);
        await tester.pumpAndSettle();
      }

      Future<void> cancel(WidgetTester tester) async {
        await tester.tap(find.text(l10nEn.dialogCancelLabel));
        await tester.pumpAndSettle();
        expect(dialog, findsNothing);
      }

      Future<void> submit(WidgetTester tester, String code) async {
        await tester.enterText(find.byType(TextField), code);
        await tester.tap(find.widgetWithText(TextButton, screen.submitLabel));
      }

      /// Scans and imports, which also shows that one dialog was open.
      Future<void> expectScanningWorks(WidgetTester tester) async {
        await see(tester);
        expect(dialog, findsOneWidget);
        expect(confirmDialog, findsOneWidget);
        await tester.tap(find.text(screen.confirmLabel));
        await tester.pumpAndSettle();
        expect(stored, hasLength(1));
        expect(find.text('screen below'), findsOneWidget);
        expect(dialog, findsNothing);
        expect(tester.takeException(), isNull);
      }

      testWidgets('a code seen behind the paste dialog opens nothing', (
        tester,
      ) async {
        await openPasteDialog(tester);
        await tester.enterText(find.byType(TextField), 'half a co');
        await see(tester);

        expect(dialog, findsOneWidget);
        expect(pasteDialog, findsOneWidget);
        expect(find.text('half a co'), findsOneWidget);
        await cancel(tester);
        expect(stored, isEmpty);
      });

      testWidgets('scanning works after Cancel', (tester) async {
        await openPasteDialog(tester);
        await see(tester);
        await cancel(tester);
        await expectScanningWorks(tester);
      });

      testWidgets('and after Back and a tap beside the dialog', (tester) async {
        await openPasteDialog(tester);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(dialog, findsNothing);
        await tester.tap(pasteButton);
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(5, 300));
        await tester.pumpAndSettle();
        expect(dialog, findsNothing);
        await expectScanningWorks(tester);
      });

      testWidgets('a code seen while the cancelled dialog fades out counts', (
        tester,
      ) async {
        await openPasteDialog(tester);
        await tester.tap(find.text(l10nEn.dialogCancelLabel));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(pasteDialog, findsOneWidget);
        await expectScanningWorks(tester);
      });

      testWidgets('an invalid pasted code says so and scanning works', (
        tester,
      ) async {
        await openPasteDialog(tester);
        await submit(tester, 'not a code');
        await tester.pumpAndSettle();
        expect(find.text(screen.errorLabel), findsOneWidget);
        if (!screen.closesOnInvalidCode) {
          await see(tester);
          expect(dialog, findsOneWidget);
          await cancel(tester);
        }
        expect(dialog, findsNothing);
        await expectScanningWorks(tester);
      });

      if (screen.closesOnInvalidCode) {
        testWidgets('scanning works after nothing was pasted', (tester) async {
          await openPasteDialog(tester);
          await submit(tester, '  ');
          await tester.pumpAndSettle();
          expect(dialog, findsNothing);
          await expectScanningWorks(tester);
        });
      }

      testWidgets('a valid pasted code is asked about and stored once', (
        tester,
      ) async {
        await openPasteDialog(tester);
        await submit(tester, screen.code);
        // Once while the paste dialog closes, once behind the question.
        camera.see(screen.code);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        await see(tester);
        await see(tester);
        expect(dialog, findsOneWidget);
        expect(confirmDialog, findsOneWidget);

        await tester.tap(find.text(screen.confirmLabel));
        await tester.pump();
        camera.see(screen.code);
        await tester.pumpAndSettle();
        expect(stored, hasLength(1));
        expect(find.text('screen below'), findsOneWidget);
        expect(dialog, findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('scanning works after refusing a pasted code', (
        tester,
      ) async {
        await openPasteDialog(tester);
        await submit(tester, screen.code);
        await tester.pumpAndSettle();
        expect(confirmDialog, findsOneWidget);
        await cancel(tester);
        expect(stored, isEmpty);
        await expectScanningWorks(tester);
      });

      testWidgets('two quick taps open one paste dialog', (tester) async {
        await open(tester);
        await tester.tap(pasteButton);
        await tester.tap(pasteButton, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(dialog, findsOneWidget);
        await cancel(tester);
        await expectScanningWorks(tester);
      });

      testWidgets('a tap right after a scan opens no paste dialog', (
        tester,
      ) async {
        await open(tester);
        camera.see(screen.code);
        await tester.idle();
        await tester.tap(pasteButton, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(dialog, findsOneWidget);
        expect(confirmDialog, findsOneWidget);
      });

      testWidgets('leaving the app with the dialog open changes nothing', (
        tester,
      ) async {
        await openPasteDialog(tester);
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
          await tester.pump();
        }
        expect(camera.calls, ['start', 'stop', 'start']);
        await see(tester);
        expect(dialog, findsOneWidget);
        expect(pasteDialog, findsOneWidget);
        await cancel(tester);
        await expectScanningWorks(tester);
      });

      Future<void> goBack(WidgetTester tester) async {
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
      }

      testWidgets('a code seen after Back opens nothing', (tester) async {
        await open(tester);
        await goBack(tester);
        // Still sliding out, so still mounted.
        expect(find.byWidget(screen.widget), findsOneWidget);
        await see(tester);

        expect(dialog, findsNothing);
        expect(find.text('screen below'), findsOneWidget);
        expect(find.byWidget(screen.widget), findsNothing);
        expect(stored, isEmpty);
        expect(tester.takeException(), isNull);
      });

      testWidgets('nor does one seen after Back from the paste dialog', (
        tester,
      ) async {
        await openPasteDialog(tester);
        // The first Back closes the dialog only, the second the screen.
        await goBack(tester);
        expect(find.byWidget(screen.widget), findsOneWidget);
        await goBack(tester);
        expect(find.byWidget(screen.widget), findsOneWidget);
        await see(tester);

        expect(dialog, findsNothing);
        expect(find.text('screen below'), findsOneWidget);
        expect(find.byWidget(screen.widget), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Back right after a scan closes only its question', (
        tester,
      ) async {
        await open(tester);
        camera.see(screen.code);
        await tester.idle();
        await tester.pump();
        expect(dialog, findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(dialog, findsNothing);
        expect(find.byWidget(screen.widget), findsOneWidget);
        await expectScanningWorks(tester);
      });

      testWidgets('a scan that arrives together with Back opens nothing', (
        tester,
      ) async {
        await open(tester);
        // Delivered only after the screen was popped, with no frame between.
        camera.see(screen.code);
        Navigator.of(tester.element(pasteButton)).pop();
        await tester.pumpAndSettle();
        expect(dialog, findsNothing);
        expect(find.text('screen below'), findsOneWidget);
        expect(find.byWidget(screen.widget), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a screen replaced behind the open dialog closes quietly', (
        tester,
      ) async {
        await openPasteDialog(tester);
        // As a profile switch does.
        unawaited(
          Navigator.of(tester.element(dialog)).pushAndRemoveUntil(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('other profile')),
            ),
            (_) => false,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('other profile'), findsOneWidget);
        expect(dialog, findsNothing);
        expect(tester.takeException(), isNull);
      });
    });
  }
}

class _Screen {
  final Widget widget;
  final Object? arguments;

  /// What the camera sees and what is pasted.
  final String code;
  final String submitLabel;
  final String confirmTitle;
  final String confirmLabel;
  final String errorLabel;
  final bool closesOnInvalidCode;

  const _Screen(
    this.widget, {
    this.arguments,
    required this.code,
    required this.submitLabel,
    required this.confirmTitle,
    required this.confirmLabel,
    required this.errorLabel,
    this.closesOnInvalidCode = true,
  });
}

const _sharedMeal = SharedMealPayload(
  version: 2,
  items: [
    SharedMealItem(
      name: 'Oats',
      brands: null,
      unit: 'g',
      amount: 50,
      energyKcal100: 370,
      carbohydrates100: 60,
      fat100: 7,
      proteins100: 13,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
      thumbnailImageUrl: null,
      mainImageUrl: null,
      source: MealSourceEntity.custom,
      code: null,
    ),
  ],
  offRefs: [],
  recipes: [],
);

/// Only the phone's side of the camera is faked: the controller is the
/// package's own.
class _FakeCamera extends MobileScannerPlatform {
  final calls = <String>[];
  final _barcodes = StreamController<BarcodeCapture?>.broadcast();

  void see(String code) =>
      _barcodes.add(BarcodeCapture(barcodes: [Barcode(rawValue: code)]));

  @override
  Stream<BarcodeCapture?> get barcodesStream => _barcodes.stream;

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Widget buildCameraView() => const SizedBox();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    calls.add('start');
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      numberOfCameras: 2,
      size: Size(480, 640),
    );
  }

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> dispose() async => calls.add('dispose');
}

class _FakeActivityBloc extends Fake implements ActivityDetailBloc {
  final List<String> _stored;

  _FakeActivityBloc(this._stored);

  @override
  Future<bool> persistActivity(
    String quantityText,
    double totalKcalBurned,
    PhysicalActivityEntity activityEntity,
    DateTime day, {
    double? sourceReportedKcal,
  }) async {
    _stored.add(activityEntity.code);
    return true;
  }
}

class _FakeSaveRecipe extends Fake implements SaveRecipeUseCase {
  final List<String> _stored;

  _FakeSaveRecipe(this._stored);

  @override
  Future<RecipeEntity> save(
    RecipeEntity recipe, {
    bool totalWeightOverridden = false,
  }) async {
    _stored.add(recipe.name);
    return recipe;
  }
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {
  final List<String> _stored;

  _FakeMealDetailBloc(this._stored);

  @override
  Future<bool> addIntake(
    BuildContext context,
    String unit,
    String amountText,
    IntakeTypeEntity type,
    MealEntity meal,
    DateTime day,
  ) async {
    _stored.add(meal.name!);
    return true;
  }
}

class _FakeCustomMeals extends Fake implements CustomMealDataSource {
  @override
  Future<void> saveCustomMeal(MealDBO mealDBO, {MealDBO? previous}) async {}
}

class _FakeCustomMealsBloc extends Fake implements CustomMealsBloc {
  @override
  void add(CustomMealsEvent event) {}
}

class _FakeRecipesBloc extends Fake implements RecipesBloc {
  @override
  void add(RecipesEvent event) {}
}

class _FakeSearch extends Fake implements SearchProductByBarcodeUseCase {}

class _FakeGetConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _FakeGetUser extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _FakeGetActivities extends Fake implements GetPhysicalActivityUsecase {
  @override
  Future<List<PhysicalActivityEntity>> getAllPhysicalActivities() async =>
      const [PhysicalActivityFixtures.vigorousRunning];
}
