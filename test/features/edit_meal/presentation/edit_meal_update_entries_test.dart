import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_logged_meal_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/fake_hive_db_provider.dart';
import '../../../helpers/fake_reload_blocs.dart';
import '../../../helpers/hive_test_setup.dart';
import '../../../helpers/test_l10n.dart';

/// The question after saving an edited custom meal: whether the diary
/// entries already logged with it take the new values too (#1467).
/// `update_logged_meal_usecase_test.dart` covers what the update does.
void main() {
  final getIt = GetIt.instance;
  late _FakeUpdateLoggedMeal updateLoggedMeal;
  late List<String> log;

  setUp(() {
    log = [];
    updateLoggedMeal = _FakeUpdateLoggedMeal(log);
    ReloadRecorder(log).register();
    getIt.registerSingleton<HomeBloc>(_RecordingHomeBloc(log));
    // The picture of a recipe opened in the editor.
    getIt.registerSingleton<CacheManager>(_FakeCacheManager());
    getIt.registerFactory<EditMealBloc>(
      () => EditMealBloc(
        _FakeGetConfigUsecase(),
        _FakeCustomMealDataSource(log),
        _FakeConfigRepository(),
        _FakeFavouriteMealRepository(),
        _FakeIntakeRepository(),
        updateLoggedMeal: updateLoggedMeal,
      ),
    );
  });

  tearDown(() async {
    await getIt.reset();
  });

  MealEntity meal({MealSourceEntity source = MealSourceEntity.custom}) =>
      MealEntity(
        code: 'uuid-oats',
        name: 'Oats',
        url: null,
        mealQuantity: '100',
        mealUnit: 'g/ml',
        servingQuantity: 100,
        servingUnit: 'g/ml',
        servingSize: null,
        nutriments: const MealNutrimentsEntity(
          energyKcal100: 370,
          carbohydrates100: 60,
          fat100: 7,
          proteins100: 13,
          sugars100: null,
          saturatedFat100: null,
          fiber100: null,
        ),
        source: source,
      );

  MealEntity custom({
    required double kcal,
    double? carbs,
    double? fat,
    double? protein,
    String? unit = 'g/ml',
    double? serving = 100,
  }) => MealEntity(
    code: 'uuid-oats',
    name: 'Oats',
    url: null,
    mealQuantity: null,
    mealUnit: unit,
    servingQuantity: serving,
    servingUnit: unit,
    servingSize: null,
    nutriments: MealNutrimentsEntity(
      energyKcal100: kcal,
      carbohydrates100: carbs,
      fat100: fat,
      proteins100: protein,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceEntity.custom,
  );

  Future<void> pumpEditor(
    WidgetTester tester, {
    bool editOnly = true,
    MealSourceEntity source = MealSourceEntity.custom,
    MealEntity? edited,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('custom meals')),
            ),
            MaterialPageRoute<void>(
              settings: RouteSettings(
                arguments: EditMealScreenArguments(
                  DateTime(2026, 10, 18),
                  edited ?? meal(source: source),
                  IntakeTypeEntity.breakfast,
                  false,
                  editOnly: editOnly,
                ),
              ),
              builder: (_) => const EditMealScreen(),
            ),
          ],
          onGenerateRoute: (settings) =>
              settings.name == NavigationOptions.mealDetailRoute
              ? MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(body: Text('meal detail')),
                )
              : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
  }

  LoggedMealUpdate update({
    int count = 3,
    int otherUnitCount = 0,
    bool servingChanged = false,
    bool hasOtherProfiles = false,
  }) => LoggedMealUpdate(
    count: count,
    otherUnitCount: otherUnitCount,
    servingChanged: servingChanged,
    hasOtherProfiles: hasOtherProfiles,
    startedOn: ProfileStamp.now(),
  );

  final question = find.text(l10nEn.editMealUpdateEntriesTitle);
  final keepButton = find.text(l10nEn.editMealUpdateEntriesKeep);
  final updateButton = find.text(l10nEn.editMealUpdateEntriesAction);

  testWidgets('no question when no entry would change', (tester) async {
    updateLoggedMeal.found = update(count: 0, otherUnitCount: 2);
    await pumpEditor(tester);
    await save(tester);

    expect(question, findsNothing);
    expect(log, ['save', 'preview']);
    expect(find.text('custom meals'), findsOneWidget);
  });

  testWidgets('the question names the entries, and only what applies', (
    tester,
  ) async {
    updateLoggedMeal.found = update();
    await pumpEditor(tester);
    await save(tester);

    expect(question, findsOneWidget);
    expect(find.textContaining('3 diary entries'), findsOneWidget);
    expect(
      find.textContaining(l10nEn.editMealUpdateEntriesServingNote),
      findsNothing,
    );
    expect(
      find.textContaining(l10nEn.editMealUpdateEntriesOtherProfilesNote),
      findsNothing,
    );
    expect(find.textContaining('different unit'), findsNothing);
  });

  testWidgets('the question names the serving, other units and other '
      'profiles when they matter', (tester) async {
    updateLoggedMeal.found = update(
      count: 1,
      otherUnitCount: 2,
      servingChanged: true,
      hasOtherProfiles: true,
    );
    await pumpEditor(tester);
    await save(tester);

    expect(find.textContaining('1 diary entry'), findsOneWidget);
    expect(
      find.textContaining(l10nEn.editMealUpdateEntriesServingNote),
      findsOneWidget,
    );
    expect(
      find.textContaining(l10nEn.editMealUpdateEntriesOtherUnitNote(2)),
      findsOneWidget,
    );
    expect(
      find.textContaining(l10nEn.editMealUpdateEntriesOtherProfilesNote),
      findsOneWidget,
    );
  });

  testWidgets('keeping them as logged saves the meal and nothing else', (
    tester,
  ) async {
    updateLoggedMeal.found = update();
    await pumpEditor(tester);
    await save(tester);
    await tester.tap(keepButton);
    await tester.pumpAndSettle();

    expect(log, ['save', 'preview']);
    expect(find.text('custom meals'), findsOneWidget);
  });

  testWidgets('dismissing the question keeps them as logged', (tester) async {
    updateLoggedMeal.found = update();
    await pumpEditor(tester);
    await save(tester);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(question, findsNothing);
    expect(log, ['save', 'preview']);
    expect(find.text('custom meals'), findsOneWidget);
  });

  testWidgets('updating changes them, then reloads Home, Diary and Trends', (
    tester,
  ) async {
    updateLoggedMeal.found = update();
    await pumpEditor(tester);
    await save(tester);
    await tester.tap(updateButton);
    await tester.pumpAndSettle();

    expect(log.take(3), ['save', 'preview', 'apply']);
    expect(
      log.skip(3),
      unorderedEquals([
        'LoadItemsEvent',
        'LoadDiaryYearEvent',
        'RefreshCalendarDayEvent',
        'RefreshTrendsEvent',
      ]),
    );
    expect(updateLoggedMeal.applied.single.code, 'uuid-oats');
    expect(find.text('custom meals'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a failed update says so and still closes the editor, since '
      'the meal is saved', (tester) async {
    updateLoggedMeal
      ..found = update()
      ..failApply = true;
    await pumpEditor(tester);
    await save(tester);
    await tester.tap(updateButton);
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.editMealUpdateEntriesFailed), findsOneWidget);
    expect(find.text(l10nEn.errorMealSave), findsNothing);
    expect(find.text('custom meals'), findsOneWidget);
    expect(log, ['save', 'preview', 'apply']);
  });

  testWidgets('a failed look at the entries does not read as a failed save', (
    tester,
  ) async {
    updateLoggedMeal.failPreview = true;
    await pumpEditor(tester);
    await save(tester);

    expect(find.byType(SnackBar), findsNothing);
    expect(question, findsNothing);
    expect(find.text('custom meals'), findsOneWidget);
  });

  testWidgets('an edit on the way to logging asks too, then goes on', (
    tester,
  ) async {
    updateLoggedMeal.found = update();
    await pumpEditor(tester, editOnly: false);
    await save(tester);
    expect(question, findsOneWidget);

    await tester.tap(updateButton);
    await tester.pumpAndSettle();
    expect(updateLoggedMeal.applied, hasLength(1));
    expect(find.text('meal detail'), findsOneWidget);
  });

  testWidgets('an edit that is not saved for next time asks nothing', (
    tester,
  ) async {
    updateLoggedMeal.found = update();
    await pumpEditor(tester, editOnly: false);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await save(tester);

    expect(question, findsNothing);
    expect(log, isEmpty);
    expect(find.text('meal detail'), findsOneWidget);
  });

  // The form reads every value back from its text fields, so saving without
  // an edit is not quite the meal that was opened: blank macros become 0.
  for (final (name, edited) in [
    ('quick-added, without macros', custom(kcal: 370)),
    (
      'with a 30 g serving and uneven values',
      custom(
        kcal: 333.3333,
        carbs: 40.1234,
        fat: 10.117,
        protein: 20.55,
        unit: 'g',
        serving: 30,
      ),
    ),
    ('without a serving', custom(kcal: 41.5, unit: 'ml', serving: null)),
    ('without a unit', custom(kcal: 41.5, unit: null, serving: null)),
  ]) {
    testWidgets('saving without an edit asks nothing: a meal $name', (
      tester,
    ) async {
      registerHiveAdaptersOnce();
      updateLoggedMeal.real = await tester.runAsync(() async {
        final intakes = await Hive.openBox<IntakeDBO>(
          'untouched_intakes',
          bytes: Uint8List(0),
        );
        final profiles = await Hive.openBox<ProfileDBO>(
          'untouched_profiles',
          bytes: Uint8List(0),
        );
        await intakes.add(
          IntakeDBO(
            id: 'logged',
            unit: 'g',
            amount: 100,
            type: IntakeTypeDBO.breakfast,
            meal: MealDBO.fromMealEntity(edited),
            dateTime: DateTime(2026, 10, 5, 12),
          ),
        );
        final db = FakeHiveDBProvider(intakeBox: intakes, profileBox: profiles);
        return UpdateLoggedMealUsecase(
          IntakeRepository(IntakeDataSource(db)),
          ConfigDataSource(db),
          db,
        );
      });
      addTearDown(() => tester.runAsync(Hive.close));
      await pumpEditor(tester, edited: edited);
      await save(tester);

      expect(log, ['save', 'preview']);
      expect(question, findsNothing);
      expect(find.text('custom meals'), findsOneWidget);
    });
  }

  testWidgets('a recipe asks nothing', (tester) async {
    updateLoggedMeal.found = update();
    await pumpEditor(tester, editOnly: false, source: MealSourceEntity.recipe);
    await save(tester);

    expect(question, findsNothing);
    expect(log, isEmpty);
  });
}

class _FakeUpdateLoggedMeal implements UpdateLoggedMealUsecase {
  final List<String> _log;
  LoggedMealUpdate? found;

  /// Looks at real entries in place of answering [found].
  UpdateLoggedMealUsecase? real;
  final applied = <MealEntity>[];
  bool failPreview = false;
  bool failApply = false;

  _FakeUpdateLoggedMeal(this._log);

  @override
  Future<LoggedMealUpdate> preview(MealEntity meal) async {
    _log.add('preview');
    if (failPreview) throw StateError('cannot read');
    return real?.preview(meal) ?? found!;
  }

  @override
  Future<int?> apply(MealEntity meal, {required ProfileStamp startedOn}) async {
    _log.add('apply');
    if (failApply) throw StateError('cannot write');
    applied.add(meal);
    return found!.count;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeCacheManager extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool? withProgress,
  }) => const Stream.empty();
}

class _RecordingHomeBloc extends Fake implements HomeBloc {
  final List<String> _log;

  _RecordingHomeBloc(this._log);

  @override
  void add(HomeEvent event) => _log.add(event.runtimeType.toString());
}

class _FakeCustomMealDataSource implements CustomMealDataSource {
  final List<String> _log;

  _FakeCustomMealDataSource(this._log);

  @override
  List<MealDBO> getAllCustomMeals() => const [];

  @override
  Future<void> saveCustomMeal(MealDBO mealDBO, {MealDBO? previous}) async =>
      _log.add('save');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeIntakeRepository implements IntakeRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetConfigUsecase implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeConfigRepository implements ConfigRepository {
  @override
  Future<String?> getCustomMealFormMode() async =>
      CustomMealFormMode.simple.name;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeFavouriteMealRepository implements FavouriteMealRepository {
  @override
  Future<void> moveFavourite(MealEntity previous, MealEntity updated) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
