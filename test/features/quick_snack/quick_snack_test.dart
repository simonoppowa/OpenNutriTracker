import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/quick_snack/domain/usecase/undo_intake_usecase.dart';
import 'package:opennutritracker/features/quick_snack/presentation/widgets/quick_snack_long_press.dart';
import 'package:opennutritracker/features/quick_snack/presentation/widgets/quick_snack_panel.dart';
import 'package:opennutritracker/features/quick_snack/util/package_share.dart';
import 'package:opennutritracker/features/scanner/data/product_not_found_exception.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/features/scanner/presentation/scanner_bloc.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/test_l10n.dart';

// #1677 from the long press to the diary and back. The panel, the scanner
// screen and its bloc, the write and the undo are the real ones; the camera,
// the product lookup and the storage are stood in for.

/// The intake box and the day's row.
class _Store {
  final intakes = <String, IntakeEntity>{};

  /// What the day held before.
  double kcal = 300;
  double carbs = 30;
  double fat = 10;
  double protein = 12;

  bool failWrite = false;
  bool failDelete = false;

  IntakeEntity get only => intakes.values.single;

  List<double> get totals => [kcal, carbs, fat, protein];
}

const _totalsBefore = [300.0, 30.0, 10.0, 12.0];

class _AddIntake extends Fake implements AddIntakeUsecase {
  final _Store store;
  _AddIntake(this.store);

  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async {
    if (store.failWrite) throw StateError('write failed');
    store.intakes[intakeEntity.id] = intakeEntity;
  }
}

class _GetIntake extends Fake implements GetIntakeUsecase {
  final _Store store;
  _GetIntake(this.store);

  @override
  Future<IntakeEntity?> getIntakeById(String intakeId) async =>
      store.intakes[intakeId];
}

class _DeleteIntake extends Fake implements DeleteIntakeUsecase {
  final _Store store;
  _DeleteIntake(this.store);

  @override
  Future<void> deleteIntake(IntakeEntity intakeEntity) async {
    if (store.failDelete) throw StateError('delete failed');
    store.intakes.remove(intakeEntity.id);
  }
}

class _TrackedDay extends Fake implements AddTrackedDayUsecase {
  final _Store store;
  final days = <DateTime>{};
  _TrackedDay(this.store);

  @override
  Future<T> changeEntryOnDay<T>(
    DateTime day,
    Future<T> Function() change, {
    String? intakeId,
    String? activityId,
  }) => change();

  @override
  Future<bool> hasTrackedDay(DateTime day) async => true;

  @override
  Future<void> addDayCaloriesTracked(DateTime day, double calories) async {
    days.add(day);
    store.kcal += calories;
  }

  @override
  Future<void> addDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {
    days.add(day);
    store.carbs += carbsTracked!;
    store.fat += fatTracked!;
    store.protein += proteinTracked!;
  }

  @override
  Future<void> removeDayCaloriesTracked(DateTime day, double calories) async {
    days.add(day);
    store.kcal -= calories;
  }

  @override
  Future<void> removeDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {
    days.add(day);
    store.carbs -= carbsTracked!;
    store.fat -= fatTracked!;
    store.protein -= proteinTracked!;
  }
}

class _GetTrackedDay extends Fake implements GetTrackedDayUsecase {
  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async => null;
}

/// The settings as the flow finds them after a scan that could still read
/// them.
class _UnreadableConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async => throw StateError('box closed');
}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {}

/// The refresh behind a logged food; its failure costs nothing.
class _Products extends Fake implements ProductsRepository {
  @override
  Future<MealEntity> getOFFProductByBarcode(
    String barcode, {
    String? knownName,
  }) async => throw StateError('offline');
}

class _Cache extends Fake implements RemoteSearchCacheDataSource {
  @override
  Future<void> touch(String barcode) async {}
}

class _Config extends Fake implements GetConfigUsecase {
  bool imperial = false;
  bool fails = false;

  @override
  Future<ConfigEntity> getConfig() async {
    if (fails) throw StateError('box closed');
    return ConfigEntity(
      true,
      true,
      false,
      AppThemeEntity.system,
      usesImperialFoodUnits: imperial,
    );
  }
}

class _Search extends Fake implements SearchProductByBarcodeUseCase {
  MealEntity? product = _bar();
  Exception? error;
  final scanned = <String>[];

  @override
  Future<MealEntity> searchProductByBarcode(String barcode) async {
    scanned.add(barcode);
    if (error case final error?) throw error;
    return product!;
  }
}

class _Camera extends MobileScannerPlatform {
  final _barcodes = StreamController<BarcodeCapture?>.broadcast();
  bool denied = false;

  void see(String code) => _barcodes.add(
    BarcodeCapture(
      barcodes: [Barcode(rawValue: code, type: BarcodeType.product)],
    ),
  );

  @override
  Stream<BarcodeCapture?> get barcodesStream => _barcodes.stream;

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Widget buildCameraView() => const ColoredBox(color: Colors.black);

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    if (denied) {
      throw const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      );
    }
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(1280, 720),
    );
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Future<void> dispose() async {}
}

/// 500 kcal, 60 g carbs, 20 g fat and 5 g protein per 100 g.
MealEntity _bar({
  String? weight = '42',
  String unit = 'g',
  double? kcal = 500,
  MealSourceEntity source = MealSourceEntity.off,
}) => MealEntity(
  code: '4000000000001',
  name: 'Chocolate bar',
  url: null,
  mealQuantity: weight,
  mealUnit: unit,
  servingQuantity: null,
  servingUnit: unit,
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: kcal,
    carbohydrates100: 60,
    fat100: 20,
    proteins100: 5,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: source,
  detailed: true,
);

void main() {
  late _Store store;
  late _TrackedDay trackedDay;
  late _Config config;
  late _Search search;
  late _Camera camera;
  late ReloadRecorder reloads;
  late List<MealDetailScreenArguments> detailScreens;
  late int plainTaps;
  late GlobalKey<NavigatorState> navigatorKey;

  setUp(() {
    store = _Store();
    trackedDay = _TrackedDay(store);
    config = _Config();
    search = _Search();
    camera = _Camera();
    MobileScannerPlatform.instance = camera;
    detailScreens = [];
    plainTaps = 0;
    navigatorKey = GlobalKey<NavigatorState>();
    reloads = ReloadRecorder()
      ..register()
      ..registerHome();
    final deleteIntake = _DeleteIntake(store);
    locator
      ..registerSingleton<GetConfigUsecase>(config)
      ..registerSingleton<UndoIntakeUsecase>(
        UndoIntakeUsecase(_GetIntake(store), deleteIntake, trackedDay),
      )
      ..registerFactory<ScannerBloc>(() => ScannerBloc(search, config))
      ..registerFactory<MealDetailBloc>(
        () => MealDetailBloc(
          _AddIntake(store),
          trackedDay,
          _KcalGoal(),
          _MacroGoal(),
          _GetTrackedDay(),
          _Products(),
          _Cache(),
          deleteIntake: deleteIntake,
        ),
      );
  });

  tearDown(() => locator.reset());

  Future<void> pumpApp(
    WidgetTester tester, {
    bool a11y = false,
    ThemeData? theme,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        theme: theme,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(accessibleNavigation: a11y),
          child: child!,
        ),
        routes: {
          NavigationOptions.scannerRoute: (_) => const ScannerScreen(),
          NavigationOptions.mealDetailRoute: (context) {
            detailScreens.add(
              ModalRoute.of(context)!.settings.arguments!
                  as MealDetailScreenArguments,
            );
            return const Scaffold(body: Text('food screen'));
          },
        },
        home: Scaffold(
          floatingActionButton: QuickSnackLongPress(
            child: Semantics(
              identifier: 'fab-add-item',
              child: FloatingActionButton(
                onPressed: () => plainTaps++,
                tooltip: 'Add',
                child: const Icon(Icons.add),
              ),
            ),
          ),
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerDocked,
          bottomNavigationBar: const BottomAppBar(height: 78),
        ),
      ),
    );
  }

  final fab = find.byType(FloatingActionButton);
  final panel = find.byType(QuickSnackPanel);
  Finder share(int eighths) => find.text(packageShareLabels[eighths]!);

  Future<void> openScanner(WidgetTester tester, {int eighths = 4}) async {
    await tester.longPress(fab);
    await tester.pumpAndSettle();
    await tester.tap(share(eighths));
    await tester.pumpAndSettle();
    expect(find.byType(ScannerScreen), findsOneWidget);
  }

  Future<void> scan(WidgetTester tester) async {
    camera.see('4000000000001');
    await tester.pumpAndSettle();
  }

  void expectNothingLogged() {
    expect(store.intakes, isEmpty);
    expect(store.totals, _totalsBefore);
    expect(reloads.log, isEmpty);
    expect(find.text(l10nEn.undoLabel), findsNothing);
  }

  void expectTotals(List<double> totals) {
    for (final (i, total) in totals.indexed) {
      expect(store.totals[i], closeTo(total, 0.0001));
    }
  }

  group('logging', () {
    testWidgets('half a 42 g bar is logged under Snack as 21 g', (
      tester,
    ) async {
      await pumpApp(tester);
      await openScanner(tester);
      await scan(tester);

      expect(find.byType(ScannerScreen), findsNothing);
      expect(detailScreens, isEmpty);
      expect(store.only.type, IntakeTypeEntity.snack);
      expect(store.only.amount, 21);
      expect(store.only.unit, 'g');
      expect(store.only.meal.code, '4000000000001');
      expectTotals([405, 42.6, 14.2, 13.05]);
      expect(find.text('Added to Snack: 21 g, Chocolate bar'), findsOneWidget);
      expect(reloads.log, contains('LoadItemsEvent'));
      expect(reloads.diaryReloaded, isTrue);
      expect(reloads.calendarDayReloaded, isTrue);
    });

    testWidgets('every share logs its own amount', (tester) async {
      search.product = _bar(weight: '80');
      await pumpApp(tester);
      for (final eighths in packageShareLabels.keys) {
        store.intakes.clear();
        await openScanner(tester, eighths: eighths);
        await scan(tester);
        expect(store.only.amount, eighths * 10);
      }
    });

    testWidgets('a drink is logged and shown in ml', (tester) async {
      search.product = _bar(weight: '330', unit: 'ml');
      await pumpApp(tester);
      await openScanner(tester);
      await scan(tester);

      expect(store.only.unit, 'ml');
      expect(find.textContaining('165 ml'), findsOneWidget);
    });

    testWidgets('imperial units change the text, not the entry', (
      tester,
    ) async {
      config.imperial = true;
      await pumpApp(tester);
      await openScanner(tester);
      await scan(tester);

      expect(find.textContaining('0.74 oz'), findsOneWidget);
      expect(store.only.amount, 21);
      expect(store.only.unit, 'g');
    });

    group('with settings that fail right after the scan', () {
      setUp(() {
        locator
          ..unregister<GetConfigUsecase>()
          ..registerSingleton<GetConfigUsecase>(_UnreadableConfig());
      });

      testWidgets('logs the share once and shows it in g', (tester) async {
        await pumpApp(tester);
        await openScanner(tester);
        await scan(tester);

        expect(store.only.amount, 21);
        expect(store.only.unit, 'g');
        expectTotals([405, 42.6, 14.2, 13.05]);
        expect(
          find.text('Added to Snack: 21 g, Chocolate bar'),
          findsOneWidget,
        );
      });

      testWidgets('opens the food screen without a package weight', (
        tester,
      ) async {
        search.product = _bar(weight: null);
        await pumpApp(tester);
        await openScanner(tester);
        await scan(tester);

        expect(detailScreens.single.usesImperialUnits, isFalse);
        expect(find.text(l10nEn.quickSnackEnterAmountSnackbar), findsOneWidget);
        expectNothingLogged();
      });

      testWidgets('says so when the write fails too', (tester) async {
        store.failWrite = true;
        await pumpApp(tester);
        await openScanner(tester);
        await scan(tester);

        expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsOneWidget);
        expectNothingLogged();
      });
    });
  });

  group('undo', () {
    testWidgets('takes the snack and its totals back', (tester) async {
      await pumpApp(tester);
      await openScanner(tester);
      await scan(tester);
      reloads.log.clear();

      await tester.tap(find.bySemanticsIdentifier('quick-snack-undo'));
      await tester.pumpAndSettle();

      expect(store.intakes, isEmpty);
      expectTotals(_totalsBefore);
      expect(trackedDay.days, hasLength(1), reason: 'the day it was added to');
      expect(find.text(l10nEn.itemDeletedSnackbar), findsOneWidget);
      expect(reloads.log, contains('LoadItemsEvent'));
      expect(reloads.diaryReloaded, isTrue);
    });

    testWidgets('an entry deleted meanwhile is not subtracted twice', (
      tester,
    ) async {
      await pumpApp(tester);
      await openScanner(tester);
      await scan(tester);
      store.intakes.clear();
      store
        ..kcal = 300
        ..carbs = 30
        ..fat = 10
        ..protein = 12;

      await tester.tap(find.text(l10nEn.undoLabel));
      await tester.pumpAndSettle();

      expect(store.totals, _totalsBefore);
      expect(find.text(l10nEn.logWaterNothingToUndoLabel), findsOneWidget);
    });

    testWidgets('an entry changed meanwhile comes off with its new amount', (
      tester,
    ) async {
      await pumpApp(tester);
      await openScanner(tester);
      await scan(tester);
      final logged = store.only;
      store.intakes[logged.id] = IntakeEntity(
        id: logged.id,
        unit: logged.unit,
        amount: 42,
        type: logged.type,
        meal: logged.meal,
        dateTime: logged.dateTime,
      );
      store
        ..kcal = 300 + 210
        ..carbs = 30 + 25.2
        ..fat = 10 + 8.4
        ..protein = 12 + 2.1;

      await tester.tap(find.text(l10nEn.undoLabel));
      await tester.pumpAndSettle();

      expect(store.intakes, isEmpty);
      expectTotals(_totalsBefore);
    });

    testWidgets('leaves another profile alone', (tester) async {
      await pumpApp(tester);
      await openScanner(tester);
      await scan(tester);
      final totals = store.totals;
      await withProfileSwitchLock(() async {});

      await tester.tap(find.text(l10nEn.undoLabel));
      await tester.pumpAndSettle();

      expect(store.intakes, hasLength(1));
      expect(store.totals, totals);
      expect(find.text(l10nEn.logWaterNothingToUndoLabel), findsOneWidget);
    });

    testWidgets('says so when it fails', (tester) async {
      await pumpApp(tester);
      await openScanner(tester);
      await scan(tester);
      final totals = store.totals;
      store.failDelete = true;

      await tester.tap(find.text(l10nEn.undoLabel));
      await tester.pumpAndSettle();

      expect(store.intakes, hasLength(1));
      expect(store.totals, totals);
      expect(find.text(l10nEn.quickSnackUndoFailedSnackbar), findsOneWidget);
    });

    testWidgets('goes away after a while, but not under a screen reader', (
      tester,
    ) async {
      for (final a11y in [false, true]) {
        await pumpApp(tester, a11y: a11y);
        await openScanner(tester);
        await scan(tester);
        await tester.pump(const Duration(seconds: 7));
        expect(find.text(l10nEn.undoLabel), findsOneWidget);
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(
          find.text(l10nEn.undoLabel),
          a11y ? findsOneWidget : findsNothing,
        );
      }
    });
  });

  group('nothing is logged', () {
    testWidgets('without a usable weight; the food screen opens', (
      tester,
    ) async {
      await pumpApp(tester);
      for (final product in [
        _bar(weight: null),
        _bar(weight: '0'),
        _bar(weight: 'abc'),
        _bar(unit: 'oz'),
        _bar(source: MealSourceEntity.custom),
        _bar(kcal: null),
      ]) {
        detailScreens.clear();
        search.product = product;
        await openScanner(tester);
        await scan(tester);

        expectNothingLogged();
        expect(find.text('food screen'), findsOneWidget);
        expect(find.text(l10nEn.quickSnackEnterAmountSnackbar), findsOneWidget);
        expect(detailScreens.last.mealEntity, same(product));
        expect(detailScreens.last.intakeTypeEntity, IntakeTypeEntity.snack);

        navigatorKey.currentState!.pop();
        await tester.pumpAndSettle();
        expect(find.byType(ScannerScreen), findsNothing);
      }
    });

    testWidgets('and an earlier confirmation gives way to that message', (
      tester,
    ) async {
      await pumpApp(tester);
      await openScanner(tester);
      await scan(tester);
      expect(find.text(l10nEn.undoLabel), findsOneWidget);

      search.product = _bar(weight: null);
      await openScanner(tester);
      await scan(tester);
      expect(find.text(l10nEn.quickSnackEnterAmountSnackbar), findsOneWidget);
      expect(find.text(l10nEn.undoLabel), findsNothing);
      expect(store.intakes, hasLength(1));
    });

    testWidgets('when the barcode is not found', (tester) async {
      search.error = ProductNotFoundException();
      await pumpApp(tester);
      await openScanner(tester);
      await scan(tester);
      expect(find.text(l10nEn.errorProductNotFound), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(fab, findsOneWidget);
      expectNothingLogged();
      expect(detailScreens, isEmpty);
    });

    testWidgets('while offline; a retry that works keeps the share', (
      tester,
    ) async {
      search.error = Exception('no connection');
      await pumpApp(tester);
      await openScanner(tester, eighths: 2);
      await scan(tester);
      expect(find.text(l10nEn.errorFetchingProductData), findsOneWidget);
      expectNothingLogged();

      search.error = null;
      await tester.tap(find.text(l10nEn.retryLabel));
      await tester.pumpAndSettle();
      expect(store.only.amount, 10.5);
    });

    testWidgets('while the settings cannot be read; the scanner says so, and '
        'Retry keeps the share', (tester) async {
      config.fails = true;
      await pumpApp(tester);
      await openScanner(tester);
      await scan(tester);
      expect(find.byType(ScannerScreen), findsOneWidget);
      expect(find.text(l10nEn.errorFetchingProductData), findsOneWidget);
      expectNothingLogged();

      config.fails = false;
      await tester.tap(find.text(l10nEn.retryLabel));
      await tester.pumpAndSettle();
      expect(store.only.amount, 21);
    });

    testWidgets('when the camera is refused', (tester) async {
      camera.denied = true;
      await pumpApp(tester);
      await openScanner(tester);
      expect(
        find.text(MobileScannerErrorCode.permissionDenied.message),
        findsOneWidget,
      );
      // The code can still be typed.
      expect(find.text(l10nEn.scannerManualEntryButton), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expectNothingLogged();
    });

    testWidgets('when the scanner is left', (tester) async {
      await pumpApp(tester);
      await openScanner(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(fab, findsOneWidget);
      expect(search.scanned, isEmpty);
      expectNothingLogged();
    });

    testWidgets('when it cannot be saved', (tester) async {
      store.failWrite = true;
      await pumpApp(tester);
      await openScanner(tester);
      await scan(tester);

      expectNothingLogged();
      expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsOneWidget);
    });

    testWidgets('when the profile changes before the write', (tester) async {
      await pumpApp(tester);
      await openScanner(tester);
      final release = Completer<void>();
      final held = withTrackedDayLock(() => release.future);
      final switched = withProfileSwitchLock(() async {});
      await scan(tester);
      release.complete();
      await held;
      await switched;
      await tester.pumpAndSettle();

      expectNothingLogged();
      expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
    });
  });

  group('the panel', () {
    testWidgets('a tap on + does what it did', (tester) async {
      await pumpApp(tester);
      await tester.tap(fab);
      await tester.pumpAndSettle();
      expect(plainTaps, 1);
      expect(panel, findsNothing);
    });

    testWidgets('a long press opens it and shows no label bubble', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.longPress(fab);
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      expect(plainTaps, 0);
      expect(find.text('Add'), findsNothing);
      expect(tester.getRect(panel).bottom, lessThan(tester.getRect(fab).top));
    });

    testWidgets('sliding onto a share and lifting picks it', (tester) async {
      await pumpApp(tester);
      final gesture = await tester.startGesture(tester.getCenter(fab));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(share(2)));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(share(6)));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(ScannerScreen), findsOneWidget);

      await scan(tester);
      expect(store.only.amount, 31.5);
    });

    testWidgets('the share under the finger stands out in the app theme', (
      tester,
    ) async {
      Color? fill(int eighths) => tester
          .widget<Material>(
            find
                .ancestor(of: share(eighths), matching: find.byType(Material))
                .first,
          )
          .color;

      for (final palette in [AppPalette.light, AppPalette.dark]) {
        await pumpApp(tester, theme: buildAppTheme(palette));
        await tester.pumpAndSettle();
        final gesture = await tester.startGesture(tester.getCenter(fab));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        expect(fill(2), fill(6));
        await gesture.moveTo(tester.getCenter(share(6)));
        await tester.pumpAndSettle();
        expect(fill(6), palette.accent);
        expect(fill(2), isNot(palette.accent));

        await gesture.moveTo(const Offset(5, 5));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(fill(6), fill(2));
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('lifting elsewhere leaves it open to tap', (tester) async {
      await pumpApp(tester);
      final gesture = await tester.startGesture(tester.getCenter(fab));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(share(2)));
      await tester.pump();
      await gesture.moveTo(const Offset(5, 5));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(ScannerScreen), findsNothing);
      expect(panel, findsOneWidget);

      await tester.tap(share(8));
      await tester.pumpAndSettle();
      expect(find.byType(ScannerScreen), findsOneWidget);
    });

    testWidgets('a tap outside and the back button close it', (tester) async {
      await pumpApp(tester);
      for (final close in <Future<void> Function()>[
        () => tester.tapAt(const Offset(5, 5)),
        () async => tester.binding.handlePopRoute(),
      ]) {
        await tester.longPress(fab);
        await tester.pumpAndSettle();
        expect(panel, findsOneWidget);
        await close();
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        expect(fab, findsOneWidget);
      }
      expect(find.byType(ScannerScreen), findsNothing);
      expectNothingLogged();
    });

    testWidgets('two quick taps open one scanner', (tester) async {
      await pumpApp(tester);
      await tester.longPress(fab);
      await tester.pumpAndSettle();
      await tester.tap(share(4));
      await tester.tap(share(4), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(ScannerScreen), findsOneWidget);
      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(navigatorKey.currentState!.canPop(), isFalse);
    });

    testWidgets('does not stay on top of a screen that opens', (tester) async {
      await pumpApp(tester);
      await tester.longPress(fab);
      await tester.pumpAndSettle();
      unawaited(
        navigatorKey.currentState!.push(
          MaterialPageRoute<void>(builder: (_) => const Scaffold()),
        ),
      );
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
    });

    testWidgets('fits a small screen with large text, and a landscape one', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      for (final size in const [Size(320, 568), Size(640, 320)]) {
        tester.view.physicalSize = size;
        await pumpApp(tester);
        await tester.pumpAndSettle();
        await tester.longPress(fab);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getRect(panel).top, greaterThanOrEqualTo(0));
        await tester.ensureVisible(share(8));
        await tester.pumpAndSettle();
        await tester.tap(share(8));
        await tester.pumpAndSettle();
        expect(find.byType(ScannerScreen), findsOneWidget);
        navigatorKey.currentState!.pop();
        await tester.pumpAndSettle();
      }
    });
  });

  testWidgets('works with a screen reader, without any gesture', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);

    // One stop: the + button, with its tap, the long press and the action.
    final button = find.semantics.byPredicate(
      (node) =>
          !node.isMergedIntoParent &&
          node.getSemanticsData().identifier == 'fab-add-item',
    );
    final node = button.evaluate().single;
    final data = node.getSemanticsData();
    final action = CustomSemanticsAction.getIdentifier(
      CustomSemanticsAction(label: l10nEn.quickSnackTitle),
    );
    expect(data.tooltip, 'Add');
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.hasAction(SemanticsAction.longPress), isTrue);
    expect(data.customSemanticsActionIds, contains(action));
    expect(node.parent!.getSemanticsData().actions, 0);

    node.owner!.performAction(node.id, SemanticsAction.customAction, action);
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('quick-snack-panel'), findsOneWidget);
    // What is behind the panel is out of reach.
    expect(button.evaluate(), isEmpty);

    for (final (eighths, percent) in const [
      (1, '12.5%'),
      (2, '25%'),
      (3, '37.5%'),
      (4, '50%'),
      (5, '62.5%'),
      (6, '75%'),
      (7, '87.5%'),
      (8, '100%'),
    ]) {
      final label = '$percent of the package';
      expect(
        find.bySemanticsIdentifier('quick-snack-share-$eighths'),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
    }
    tester.semantics.tap(find.semantics.byLabel('37.5% of the package'));
    await tester.pumpAndSettle();
    await scan(tester);
    expect(store.only.amount, 15.75);
    handle.dispose();
  });
}
