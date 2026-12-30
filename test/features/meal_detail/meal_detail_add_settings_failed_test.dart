import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/test_l10n.dart';

/// Add on the food page while the settings cannot be read. Everything below
/// the sheet is the real thing, so the write meets the same failure.
class _Db extends FakeHiveDBProvider {
  _Db({super.configBox, super.intakeBox, super.trackedDayBox});

  /// How many of the next reads of the settings fail.
  int failingReads = 0;

  @override
  Box<ConfigDBO> get appConfigBox {
    if (failingReads > 0) {
      failingReads--;
      throw StateError('settings unreadable');
    }
    return super.appConfigBox;
  }
}

const _always = 1 << 30;

class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  _KcalGoal(this._config);
  final ConfigRepository _config;

  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async {
    // As the real one: the goal needs the settings.
    await _config.getConfig();
    return 2000;
  }
}

class _AddIntake extends AddIntakeUsecase {
  _AddIntake(super.repository);
  bool fails = false;

  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async {
    if (fails) throw StateError('disk full');
    await super.addIntake(intakeEntity);
  }
}

class _Products extends Fake implements ProductsRepository {}

class _Cache extends Fake implements RemoteSearchCacheDataSource {}

/// 200 kcal per 100 g; no barcode, so nothing is refreshed after logging.
const _toast = MealEntity(
  code: null,
  name: 'Toast',
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: 200,
    carbohydrates100: 40,
    fat100: 2,
    proteins100: 6,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

void main() {
  var boxTag = 0;
  late _Db db;
  late ConfigDataSource settings;
  late _AddIntake addIntake;
  late AddTrackedDayUsecase addTrackedDay;
  late ReloadRecorder reloads;

  final evening = DateTime(2026, 10, 11, 20, 15);

  setUpAll(registerHiveAdaptersOnce);

  Future<void> setUpStore() async {
    DayBoundaryCalc.clock = () => evening;
    Future<Box<T>> box<T>(String name) =>
        Hive.openBox<T>('add_settings_${name}_$boxTag', bytes: Uint8List(0));
    boxTag++;
    db = _Db(
      configBox: await box<ConfigDBO>('config'),
      intakeBox: await box<IntakeDBO>('intake'),
      trackedDayBox: await box<TrackedDayDBO>('day'),
    );
    settings = ConfigDataSource(db);
    await settings.initializeConfig();
    final config = ConfigRepository(settings);
    final intakes = IntakeRepository(IntakeDataSource(db));
    final days = TrackedDayRepository(TrackedDayDataSource(db));
    final getIntake = GetIntakeUsecase(
      intakes,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    addIntake = _AddIntake(intakes);
    addTrackedDay = AddTrackedDayUsecase(days);
    reloads = ReloadRecorder()
      ..register()
      ..registerHome();
    locator
      ..registerSingleton<GetConfigUsecase>(GetConfigUsecase(config))
      ..registerSingleton<GetIntakeUsecase>(getIntake)
      ..registerSingleton<MealDetailBloc>(
        MealDetailBloc(
          addIntake,
          addTrackedDay,
          _KcalGoal(config),
          GetMacroGoalUsecase(config),
          GetTrackedDayUsecase(days),
          _Products(),
          _Cache(),
          deleteIntake: DeleteIntakeUsecase(intakes),
        ),
      );
    addTearDown(locator<MealDetailBloc>().close);
  }

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await locator.reset();
  });

  /// Opens the sheet on a page above Home, as the food page is.
  Future<void> openSheet(
    WidgetTester tester, {
    DateTime? day,
    LogTray? logTray,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        onGenerateInitialRoutes: (_) => [
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('home')),
          ),
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: MealDetailBottomSheet(
                product: _toast,
                day: day ?? evening,
                intakeTypeEntity: IntakeTypeEntity.breakfast,
                quantityTextController: TextEditingController(text: '100'),
                mealDetailBloc: locator<MealDetailBloc>(),
                selectedUnit: 'g',
                logTray: logTray,
                onQuantityOrUnitChanged: (_, _) {},
              ),
            ),
          ),
        ],
        onGenerateRoute: (_) => null,
      ),
    );
    await tester.pumpAndSettle();
  }

  final add = find.byIcon(Icons.add_rounded);
  final question = find.byType(AlertDialog);

  Future<void> tapAdd(WidgetTester tester) async {
    await tester.tap(add);
    await tester.pumpAndSettle();
  }

  Future<void> alreadyLogged(DateTime at) => db.intakeBox.add(
    IntakeDBO.fromIntakeEntity(
      IntakeEntity(
        id: 'logged',
        unit: 'g',
        amount: 50,
        type: IntakeTypeEntity.breakfast,
        meal: _toast,
        dateTime: at,
      ),
    ),
  );

  /// The amounts in the diary, and the calories on each day's row.
  List<double> amounts() => [for (final i in db.intakeBox.values) i.amount];
  Map<Object?, double> kcal() => {
    for (final MapEntry(:key, :value) in db.trackedDayBox.toMap().entries)
      key: value.caloriesTracked,
  };

  void expectLoggedOnce({String day = '2026-10-11'}) {
    expect(amounts(), [100]);
    expect(kcal(), {day: 200});
    expect(
      find.text(l10nEn.quickAddAddedSnack(l10nEn.breakfastLabel)),
      findsOneWidget,
    );
    expect(find.text('home'), findsOneWidget);
    expect(reloads.log, contains('LoadItemsEvent'));
  }

  /// Tries again once the message is gone.
  Future<void> tapAddAgain(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tapAdd(tester);
  }

  void expectNotAdded() {
    expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsOneWidget);
    expect(find.byType(MealDetailBottomSheet), findsOneWidget);
    expect(amounts(), isEmpty);
    expect(kcal().values, everyElement(0));
    expect(reloads.log, isEmpty);
  }

  group('one failed read', () {
    testWidgets('logs the food', (tester) async {
      await setUpStore();
      await openSheet(tester);
      db.failingReads = 1;
      await tapAdd(tester);

      expect(question, findsNothing);
      expectLoggedOnce();
    });

    testWidgets('and two taps log it once', (tester) async {
      await setUpStore();
      await openSheet(tester);
      db.failingReads = 1;
      await tester.tap(add);
      await tester.tap(add, warnIfMissed: false);
      await tester.pumpAndSettle();

      expectLoggedOnce();
    });

    testWidgets('still asks about a food already in the meal', (tester) async {
      await setUpStore();
      await alreadyLogged(DateTime(2026, 10, 11, 8, 5));
      await openSheet(tester);
      db.failingReads = 1;
      await tapAdd(tester);

      expect(find.text(l10nEn.duplicateMealDialogContent), findsOneWidget);
      expect(amounts(), [50]);

      await tester.tap(find.text(l10nEn.dialogCancelLabel));
      await tester.pumpAndSettle();
      expect(amounts(), [50]);

      db.failingReads = 1;
      await tapAdd(tester);
      await tester.tap(
        find.descendant(of: question, matching: find.text(l10nEn.addLabel)),
      );
      await tester.pumpAndSettle();
      expect(amounts(), [50, 100]);
      expect(kcal(), {'2026-10-11': 200});
    });

    // Midnight stands in for the user's own day start in the question only.
    testWidgets('files the food by the user\'s own day start', (tester) async {
      await setUpStore();
      await settings.setConfigDayStartOffsetHours(4);
      final night = DateTime(2026, 10, 11, 2, 10);
      DayBoundaryCalc.clock = () => night;
      await openSheet(tester, day: night);
      db.failingReads = 1;
      await tapAdd(tester);

      expectLoggedOnce(day: '2026-10-10');
    });

    testWidgets('puts the food on the list once', (tester) async {
      await setUpStore();
      final tray = LogTray()
        ..add(
          LogTrayItem(meal: _toast, unit: 'g', amount: 30, amountLabel: '30 g'),
        );
      addTearDown(tray.dispose);
      await openSheet(tester, logTray: tray);
      db.failingReads = 1;
      await tapAdd(tester);

      expect([for (final item in tray.items) item.amount], [30, 100]);
      expect(amounts(), isEmpty);
    });

    testWidgets('then a failed write says so, and trying again logs it once', (
      tester,
    ) async {
      await setUpStore();
      await openSheet(tester);
      db.failingReads = 1;
      addIntake.fails = true;
      await tapAdd(tester);
      expectNotAdded();

      addIntake.fails = false;
      await tapAddAgain(tester);
      expectLoggedOnce();
    });
  });

  group('settings that stay unreadable', () {
    // Which day a clock reading belongs to depends on them, so the write
    // refuses rather than guess.
    testWidgets('say the food was not added, and trying again once they are '
        'back logs it once', (tester) async {
      await setUpStore();
      await openSheet(tester);
      db.failingReads = _always;
      await tapAdd(tester);
      expectNotAdded();

      db.failingReads = 0;
      await tapAddAgain(tester);
      expectLoggedOnce();
    });

    testWidgets('do not keep a food off a day of the Diary that has a row', (
      tester,
    ) async {
      await setUpStore();
      final day = DateTime.utc(2026, 10, 9);
      await addTrackedDay.addNewTrackedDay(day, 2000, 250, 70, 100);
      await openSheet(tester, day: day);
      db.failingReads = _always;
      await tapAdd(tester);

      expectLoggedOnce(day: '2026-10-09');
    });

    testWidgets('say so for a day of the Diary without one', (tester) async {
      await setUpStore();
      await openSheet(tester, day: DateTime.utc(2026, 10, 9));
      db.failingReads = _always;
      await tapAdd(tester);
      expectNotAdded();
    });
  });
}
