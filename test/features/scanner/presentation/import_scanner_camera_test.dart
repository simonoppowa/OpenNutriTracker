import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_activity_payload.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_meal_payload.dart';
import 'package:opennutritracker/features/home/presentation/screens/import_activity_scanner_screen.dart';
import 'package:opennutritracker/features/home/presentation/screens/import_meal_scanner_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/domain/entity/shared_recipe_payload.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/import_recipe_scanner_screen.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

/// The camera of the four scan screens beside the barcode scanner, on the
/// real [MobileScannerController]. It throws when it is used too early, and
/// nobody awaits the calls made when the app goes away and comes back.
void main() {
  late _FakeCamera camera;
  late List<LogRecord> warnings;

  setUp(() {
    final realCamera = MobileScannerPlatform.instance;
    camera = _FakeCamera();
    MobileScannerPlatform.instance = camera;
    MobileScannerController.resetPlatformSessionOwner();
    addTearDown(() => MobileScannerPlatform.instance = realCamera);

    warnings = [];
    final log = Logger.root.onRecord
        .where((record) => record.level >= Level.WARNING)
        .listen(warnings.add);
    addTearDown(log.cancel);

    locator
      ..registerSingleton<ActivityDetailBloc>(_FakeActivityBloc())
      ..registerSingleton<GetPhysicalActivityUsecase>(_FakeGetActivities())
      ..registerSingleton<GetUserUsecase>(_FakeGetUser())
      ..registerSingleton<MealDetailBloc>(_FakeMealDetailBloc())
      ..registerSingleton<SearchProductByBarcodeUseCase>(_FakeSearch())
      ..registerSingleton<GetConfigUsecase>(_FakeGetConfig())
      ..registerFactory<EditMealBloc>(
        () => EditMealBloc(
          _FakeGetConfig(),
          _FakeCustomMeals(),
          _FakeConfigRepository(),
          _FakeFavourites(),
          _FakeIntakes(),
        ),
      );
  });

  tearDown(() async => locator.reset());

  final scanner = find.byType(MobileScanner);

  /// Opens [screen] over another one. The editor's camera page is private, so
  /// that one is opened with the editor's own button.
  Future<void> open(WidgetTester tester, _Screen screen) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
    if (screen.widget is EditMealScreen) {
      await tester.tap(find.byTooltip(l10nEn.customMealBarcodeScanButton));
      await tester.pumpAndSettle();
    }
    expect(scanner, findsOneWidget);
    expect(camera.calls, ['start']);
  }

  Future<void> leaveApp(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
  }

  Future<void> returnToApp(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  }

  Future<void> goBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    // Still sliding out, so still mounted.
    expect(scanner, findsOneWidget);
  }

  final screens = <String, _Screen>{
    'activity import': _Screen(
      const ImportActivityScannerScreen(),
      code: const SharedActivityPayload(
        version: 1,
        items: [SharedActivityItem(code: '12150', duration: 30)],
      ).toJsonString(),
    ),
    'meal import': _Screen(
      const ImportMealScannerScreen(),
      arguments: ImportMealScannerArguments(
        IntakeTypeEntity.breakfast,
        AddMealType.breakfastType,
        DateTime(2026, 5, 21),
      ),
      code: _sharedMeal.toJsonString(),
    ),
    'recipe import': _Screen(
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
    ),
    'food barcode': _Screen(
      const EditMealScreen(),
      arguments: EditMealScreenArguments(
        DateTime(2026, 5, 21),
        MealEntity.empty(),
        IntakeTypeEntity.breakfast,
        false,
      ),
      code: '4006381333931',
    ),
  };

  for (final MapEntry(key: name, value: screen) in screens.entries) {
    group(name, () {
      testWidgets('no button throws before the camera runs', (tester) async {
        // As long as the permission prompt is open.
        camera.holdStart = true;
        await open(tester, screen);
        // None of these screens has a flash or flip button. One that gets
        // them has to turn them off here.
        final buttons = find.descendant(
          of: find.byType(AppBar).last,
          matching: find.byType(IconButton),
        );
        for (final icon in [
          Icons.flash_off_rounded,
          Icons.flash_on_rounded,
          Icons.flip_camera_android_rounded,
        ]) {
          expect(find.byIcon(icon), findsNothing);
        }
        expect(buttons, findsNWidgets(screen.widget is EditMealScreen ? 1 : 3));
        // The paste button (first after Back) and the orientation lock.
        for (var i = 1; i < buttons.evaluate().length; i++) {
          await tester.tap(buttons.at(i));
          await tester.pumpAndSettle();
          if (find.byType(AlertDialog).evaluate().isNotEmpty) {
            await tester.tap(find.text(l10nEn.dialogCancelLabel));
            await tester.pumpAndSettle();
          }
        }
        // Neither does leaving the app: the camera is not touched.
        await leaveApp(tester);
        await returnToApp(tester);

        expect(tester.takeException(), isNull);
        expect(camera.calls, ['start']);
      });

      testWidgets('without the camera permission nothing throws', (
        tester,
      ) async {
        camera.startError = const MobileScannerException(
          errorCode: MobileScannerErrorCode.permissionDenied,
        );
        await open(tester, screen);
        await leaveApp(tester);
        await returnToApp(tester);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(camera.calls, ['start']);
        expect(
          find.text(MobileScannerErrorCode.permissionDenied.message),
          findsOneWidget,
        );
      });

      testWidgets('leaving the app stops the camera, returning starts it', (
        tester,
      ) async {
        await open(tester, screen);
        await leaveApp(tester);
        expect(camera.calls, ['start', 'stop']);
        await returnToApp(tester);

        expect(tester.takeException(), isNull);
        expect(camera.calls, ['start', 'stop', 'start']);
        expect(warnings, isEmpty);
      });

      testWidgets('leaving and returning during a restart is only logged', (
        tester,
      ) async {
        await open(tester, screen);
        camera.holdStart = true;
        await leaveApp(tester);
        await returnToApp(tester);
        await leaveApp(tester);
        await returnToApp(tester);

        expect(tester.takeException(), isNull);
        expect(warnings.single.error, isA<MobileScannerException>());
        expect(camera.calls, ['start', 'stop', 'start']);

        // The restart that was under way carries on, and scanning works.
        camera.finishStart();
        await tester.pumpAndSettle();
        camera.see(screen.code);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(screen.result, findsOneWidget);
      });

      testWidgets('a camera that fails to stop is only logged', (tester) async {
        await open(tester, screen);
        camera.stopError = PlatformException(code: 'camera');
        await leaveApp(tester);
        await returnToApp(tester);

        expect(tester.takeException(), isNull);
        expect(warnings.single.error, camera.stopError);
      });

      testWidgets('so is one that fails to close with the screen', (
        tester,
      ) async {
        await open(tester, screen);
        camera.disposeError = PlatformException(code: 'camera');
        await goBack(tester);
        await tester.pumpAndSettle();

        expect(scanner, findsNothing);
        expect(tester.takeException(), isNull);
        expect(warnings.single.error, camera.disposeError);
      });

      for (final restart in [false, true]) {
        testWidgets('leaving the screen during a '
            '${restart ? 'restart' : 'start'} ends the camera work', (
          tester,
        ) async {
          camera.holdStart = !restart;
          await open(tester, screen);
          if (restart) {
            camera.holdStart = true;
            await leaveApp(tester);
            await returnToApp(tester);
          }
          await goBack(tester);
          await tester.pumpAndSettle();
          expect(scanner, findsNothing);
          camera.finishStart();
          await tester.pumpAndSettle();
          final calls = [...camera.calls];
          await leaveApp(tester);
          await returnToApp(tester);
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(camera.calls, calls);
          expect(calls.last, 'dispose');
          expect(warnings, isEmpty);
        });
      }

      testWidgets('a screen that is closing does not restart the camera', (
        tester,
      ) async {
        await open(tester, screen);
        await goBack(tester);
        await leaveApp(tester);
        await returnToApp(tester);
        expect(scanner, findsOneWidget);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(scanner, findsNothing);
        expect(camera.calls, ['start', 'stop', 'dispose']);
      });

      testWidgets('a scan result stays when the app returns', (tester) async {
        await open(tester, screen);
        camera.see(screen.code);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        await leaveApp(tester);
        await returnToApp(tester);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(screen.result, findsOneWidget);

        if (screen.widget is EditMealScreen) {
          // The result has closed the camera page.
          expect(camera.calls, ['start', 'stop', 'dispose']);
          return;
        }
        // The camera sees the code again behind the dialog.
        camera.see(screen.code);
        await tester.pumpAndSettle();
        expect(screen.result, findsOneWidget);

        // It runs again, so after Cancel the next scan works at once.
        await tester.tap(find.text(l10nEn.dialogCancelLabel));
        await tester.pumpAndSettle();
        expect(screen.result, findsNothing);
        camera.see(screen.code);
        await tester.pumpAndSettle();
        expect(screen.result, findsOneWidget);
        expect(camera.calls, ['start', 'stop', 'start']);
      });
    });
  }
}

class _Screen {
  final Widget widget;
  final Object? arguments;

  /// What the camera sees.
  final String code;

  const _Screen(this.widget, {this.arguments, required this.code});

  /// Where a scan of [code] leads.
  Finder get result =>
      widget is EditMealScreen ? find.text(code) : find.byType(AlertDialog);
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

/// Only the phone's side of the camera is faked: the controller that decides
/// what throws is the package's own.
class _FakeCamera extends MobileScannerPlatform {
  final calls = <String>[];
  MobileScannerException? startError;
  PlatformException? stopError;
  PlatformException? disposeError;

  /// Whether [start] waits for [finishStart].
  bool holdStart = false;
  Completer<void>? _start;

  StreamController<BarcodeCapture?>? _barcodes;

  void finishStart() => _start!.complete();

  void see(String code) =>
      _barcodes!.add(BarcodeCapture(barcodes: [Barcode(rawValue: code)]));

  @override
  Stream<BarcodeCapture?> get barcodesStream =>
      (_barcodes = StreamController<BarcodeCapture?>()).stream;

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Widget buildCameraView() => const SizedBox();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    calls.add('start');
    if (holdStart) await (_start = Completer<void>()).future;
    if (startError != null) throw startError!;
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      numberOfCameras: 2,
      size: Size(480, 640),
    );
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    if (stopError != null) throw stopError!;
  }

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    if (disposeError != null) throw disposeError!;
  }
}

class _FakeActivityBloc extends Fake implements ActivityDetailBloc {}

class _FakeGetActivities extends Fake implements GetPhysicalActivityUsecase {}

class _FakeGetUser extends Fake implements GetUserUsecase {}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeSearch extends Fake implements SearchProductByBarcodeUseCase {}

class _FakeCustomMeals extends Fake implements CustomMealDataSource {}

class _FakeFavourites extends Fake implements FavouriteMealRepository {}

class _FakeIntakes extends Fake implements IntakeRepository {}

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
