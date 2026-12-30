import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/repository/prepared_food_repository.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/prepared_food_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/features/quick_snack/domain/usecase/undo_intake_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/recipes/domain/usecase/eat_prepared_food_usecase.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/keep_portions.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/prepared_food_tab.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/fake_reload_blocs.dart';
import '../../../../helpers/test_l10n.dart';

MealEntity _meal({
  String name = 'Chili',
  String? total = '1200',
  double? serving = 300,
  MealSourceEntity source = MealSourceEntity.recipe,
}) => MealEntity(
  code: 'chili',
  name: name,
  url: null,
  mealQuantity: total,
  mealUnit: 'g',
  servingQuantity: serving,
  servingUnit: 'g',
  servingSize: null,
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 100,
    carbohydrates100: 10,
    fat100: 5,
    proteins100: 8,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: source,
);

/// The list in memory. The rules for what is left have their own tests in
/// prepared_food_test.dart.
class _FakePreparedFood extends Fake implements PreparedFoodRepository {
  List<PreparedFoodEntity> foods = [];
  final added = <(String?, double, double)>[];
  bool failReads = false;
  bool failWrites = false;

  @override
  Future<void> deleteLongUsedUp() async {
    if (failReads) throw HiveError('box is closed');
  }

  @override
  Future<List<PreparedFoodEntity>> getPreparedFood() async => [...foods];

  @override
  Future<void> addPreparedFood(
    MealEntity meal, {
    required double portions,
    required double portionSize,
  }) async {
    if (failWrites) throw HiveError('disk full');
    added.add((meal.name, portions, portionSize));
  }

  @override
  Future<void> linkIntake(
    String id,
    String intakeId, {
    required double portions,
  }) async {}

  @override
  Future<Future<void> Function()?> removePreparedFood(String id) async {
    final removed = foods;
    foods = [];
    return () async => foods = removed;
  }
}

class _FakeConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async => _FakeConfigEntity();
}

class _FakeConfigEntity extends Fake implements ConfigEntity {
  @override
  List<IntakeTypeEntity> get meals => [
    IntakeTypeEntity.breakfast,
    IntakeTypeEntity.extra('Second breakfast'),
    ...IntakeTypeEntity.values.skip(1),
  ];

  @override
  Map<String, int> get mealKcalSharesPct => {
    ConfigEntity.mealKeyBreakfast: 0,
    ConfigEntity.mealKeyLunch: 100,
    ConfigEntity.mealKeyDinner: 0,
    ConfigEntity.mealKeySnack: 0,
  };
}

class _FakeUndo extends Fake implements UndoIntakeUsecase {
  final undone = <String>[];

  @override
  Future<bool> undoIntake(
    String intakeId, {
    required ProfileStamp loggedOn,
  }) async {
    undone.add(intakeId);
    return true;
  }
}

class _FakeHome extends Fake implements HomeBloc {
  int reloads = 0;

  @override
  void add(HomeEvent event) => reloads++;
}

void main() {
  late _FakePreparedFood repository;
  late List<IntakeEntity> logged;
  late _FakeUndo undo;
  late _FakeHome home;
  late ReloadRecorder reloads;
  late bool failLogging;

  setUp(() {
    repository = _FakePreparedFood();
    logged = [];
    failLogging = false;
    locator
      ..registerSingleton<PreparedFoodRepository>(repository)
      ..registerLazySingleton<PreparedFoodBloc>(
        // Built inside the test, so that its stream runs on the test clock.
        () => PreparedFoodBloc(repository),
      )
      ..registerSingleton<GetConfigUsecase>(_FakeConfig())
      ..registerSingleton<UndoIntakeUsecase>(undo = _FakeUndo())
      ..registerSingleton<HomeBloc>(home = _FakeHome())
      ..registerSingleton<EatPreparedFoodUsecase>(
        EatPreparedFoodUsecase(repository, (intake) async {
          if (failLogging) throw StateError('not stored');
          logged.add(intake);
        }),
      );
    reloads = ReloadRecorder()..register();
  });

  tearDown(() => locator.reset());

  PreparedFoodEntity food({double left = 3, String name = 'Chili'}) =>
      PreparedFoodEntity(
        id: 'chili',
        meal: _meal(name: name),
        portionsLeft: left,
        portionSize: 300,
      );

  Future<void> pump(WidgetTester tester, Widget body, {double text = 1}) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: Scaffold(body: body),
      ),
    );
  }

  Future<void> pumpTab(WidgetTester tester, {double text = 1}) async {
    locator<PreparedFoodBloc>().add(const LoadPreparedFoodEvent());
    await pump(tester, const PreparedFoodTab(), text: text);
    await tester.pumpAndSettle();
  }

  Future<void> openKeepDialog(
    WidgetTester tester,
    MealEntity meal, {
    int? recipeServings,
  }) async {
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => keepPortionsForLater(
            context,
            meal,
            recipeServings: recipeServings,
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  String fieldText(WidgetTester tester, int index) => tester
      .widget<TextFormField>(find.byType(TextFormField).at(index))
      .controller!
      .text;

  Future<void> eat(WidgetTester tester, [String? portions]) async {
    await tester.tap(find.text(l10nEn.preparedFoodEatLabel));
    await tester.pumpAndSettle();
    if (portions != null) {
      await tester.enterText(find.byType(TextFormField), portions);
    }
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(l10nEn.preparedFoodEatLabel),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('list', () {
    testWidgets('says what is left, and how large a portion is', (
      tester,
    ) async {
      repository.foods = [food(left: 2.5)];
      await pumpTab(tester);
      expect(find.text('Chili'), findsOneWidget);
      expect(find.text('2.5 portions left · 300 g each'), findsOneWidget);
    });

    testWidgets('one portion is singular', (tester) async {
      repository.foods = [food(left: 1)];
      await pumpTab(tester);
      expect(find.text('1 portion left · 300 g each'), findsOneWidget);
    });

    testWidgets('empty and failed are told apart', (tester) async {
      await pumpTab(tester);
      expect(find.text(l10nEn.preparedFoodEmptyLabel), findsOneWidget);

      repository.failReads = true;
      locator<PreparedFoodBloc>().add(const LoadPreparedFoodEvent());
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.preparedFoodLoadErrorLabel), findsOneWidget);
    });

    testWidgets('a long name fits a small screen with large text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      repository.foods = [food(name: 'Slow-cooked chili with beans ' * 4)];
      await pumpTab(tester, text: 2);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text(l10nEn.preparedFoodEatLabel));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('eating', () {
    testWidgets('logs one portion to the suggested meal by default', (
      tester,
    ) async {
      repository.foods = [food()];
      await pumpTab(tester);
      await eat(tester);

      expect(logged.single.amount, 300);
      // The only meal the profile uses, whatever the time of day.
      expect(logged.single.type, IntakeTypeEntity.lunch);
      expect(find.text('Added to Lunch'), findsOneWidget);
      expect(home.reloads, greaterThan(0));
      expect(reloads.diaryReloaded && reloads.calendarDayReloaded, isTrue);
    });

    testWidgets('takes a typed amount and another meal', (tester) async {
      repository.foods = [food()];
      await pumpTab(tester);
      await tester.tap(find.text(l10nEn.preparedFoodEatLabel));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '1,5');
      await tester.tap(find.text('Lunch'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dinner').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.preparedFoodEatLabel).last);
      await tester.pumpAndSettle();

      expect(logged.single.amount, 450);
      expect(logged.single.type, IntakeTypeEntity.dinner);
    });

    testWidgets('an extra meal is offered in its place (#1562)', (
      tester,
    ) async {
      repository.foods = [food()];
      await pumpTab(tester);
      await tester.tap(find.text(l10nEn.preparedFoodEatLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lunch'));
      await tester.pumpAndSettle();
      double top(String text) => tester.getTopLeft(find.text(text).last).dy;
      expect(
        ['Breakfast', 'Second breakfast', 'Lunch', 'Dinner', 'Snack'].map(top),
        isSorted<num>(),
      );
      await tester.tap(find.text('Second breakfast').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.preparedFoodEatLabel).last);
      await tester.pumpAndSettle();

      expect(logged.single.type, IntakeTypeEntity.extra('Second breakfast'));
    });

    testWidgets('refuses nothing, no number and more than is left', (
      tester,
    ) async {
      repository.foods = [food()];
      await pumpTab(tester);
      await tester.tap(find.text(l10nEn.preparedFoodEatLabel));
      await tester.pumpAndSettle();
      for (final bad in ['', '0', 'x', '3.5']) {
        await tester.enterText(find.byType(TextFormField), bad);
        await tester.tap(find.text(l10nEn.preparedFoodEatLabel).last);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget, reason: '"$bad"');
      }
      await tester.tap(find.text(l10nEn.dialogCancelLabel));
      await tester.pumpAndSettle();
      expect(logged, isEmpty);
    });

    testWidgets('the shown rest means all of the rest', (tester) async {
      repository.foods = [food(left: 1 / 3)];
      await pumpTab(tester);
      await eat(tester);
      expect(logged.single.amount, closeTo(100, 1e-9));
    });

    testWidgets('undo takes the entry back', (tester) async {
      repository.foods = [food(left: 1)];
      await pumpTab(tester);
      await eat(tester);
      await tester.tap(find.text(l10nEn.undoLabel));
      await tester.pumpAndSettle();
      expect(undo.undone, [logged.single.id]);
      expect(find.text(l10nEn.preparedFoodUndoErrorLabel), findsNothing);
    });

    testWidgets('a failure is said, without an undo', (tester) async {
      failLogging = true;
      repository.foods = [food()];
      await pumpTab(tester);
      await eat(tester);
      expect(find.text(l10nEn.preparedFoodSaveErrorLabel), findsOneWidget);
      expect(find.text(l10nEn.undoLabel), findsNothing);
    });
  });

  // Its 100 per serving is a placeholder, so it is never shown as a weight.
  group('a food without a weight (#1751)', () {
    MealEntity counted(MealSourceEntity source) =>
        _meal(source: source).asCountedInServings();

    testWidgets('is listed and logged in servings', (tester) async {
      for (final (size, shown) in [
        (100.0, '3 portions left · 1 serving each'),
        (150.0, '3 portions left · 1.5 servings each'),
      ]) {
        logged.clear();
        repository.foods = [
          PreparedFoodEntity(
            id: 'chili',
            meal: counted(MealSourceEntity.custom),
            portionsLeft: 3,
            portionSize: size,
          ),
        ];
        await pumpTab(tester);
        expect(find.text(shown), findsOneWidget);

        await eat(tester, '2');
        expect(logged.single.amount, 2 * size);
        expect(logged.single.unit, 'serving');
      }
    });

    testWidgets('is kept in servings', (tester) async {
      await openKeepDialog(tester, counted(MealSourceEntity.custom));
      expect(find.text('One portion (serving)'), findsOneWidget);
      expect(fieldText(tester, 0), '1');
      expect(fieldText(tester, 1), '1');

      await tester.enterText(find.byType(TextFormField).first, '3');
      await tester.enterText(find.byType(TextFormField).last, '1.5');
      await tester.tap(find.text(l10nEn.buttonSaveLabel));
      await tester.pumpAndSettle();
      expect(repository.added, [('Chili', 3.0, 150.0)]);
    });

    testWidgets('a recipe starts on its servings', (tester) async {
      await openKeepDialog(
        tester,
        counted(MealSourceEntity.recipe),
        recipeServings: 4,
      );
      expect(fieldText(tester, 0), '4');
      expect(fieldText(tester, 1), '1');

      // A double batch: more portions of the same size.
      await tester.enterText(find.byType(TextFormField).first, '8');
      await tester.tap(find.text(l10nEn.buttonSaveLabel));
      await tester.pumpAndSettle();
      expect(repository.added, [('Chili', 8.0, 100.0)]);
    });

    testWidgets('portions share a recipe without servings, unrounded', (
      tester,
    ) async {
      await openKeepDialog(tester, counted(MealSourceEntity.recipe));
      expect(fieldText(tester, 0), '1');
      await tester.enterText(find.byType(TextFormField).first, '3');
      expect(fieldText(tester, 1), '0.33');

      await tester.tap(find.text(l10nEn.buttonSaveLabel));
      await tester.pumpAndSettle();
      final (_, portions, size) = repository.added.single;
      expect(portions * size, closeTo(100, 1e-9));
    });
  });

  testWidgets('removing can be undone', (tester) async {
    repository.foods = [food()];
    await pumpTab(tester);
    await tester.tap(find.byTooltip(l10nEn.preparedFoodRemoveLabel));
    await tester.pumpAndSettle();
    expect(find.text('Chili'), findsNothing);

    await tester.tap(find.text(l10nEn.undoLabel));
    await tester.pumpAndSettle();
    expect(find.text('Chili'), findsOneWidget);
  });

  group('keeping portions', () {
    testWidgets('a recipe starts on its servings', (tester) async {
      await openKeepDialog(tester, _meal());
      expect(fieldText(tester, 0), '4');
      expect(fieldText(tester, 1), '300');

      // A double batch: more portions of the same size.
      await tester.enterText(find.byType(TextFormField).first, '8');
      await tester.tap(find.text(l10nEn.buttonSaveLabel));
      await tester.pumpAndSettle();
      expect(repository.added, [('Chili', 8.0, 300.0)]);
      expect(find.text(l10nEn.preparedFoodKeptLabel), findsOneWidget);
    });

    testWidgets('without servings the portions share the whole amount', (
      tester,
    ) async {
      await openKeepDialog(tester, _meal(serving: null));
      expect(fieldText(tester, 1), '1200');
      await tester.enterText(find.byType(TextFormField).first, '3');
      expect(fieldText(tester, 1), '400');

      // A size the user typed stays.
      await tester.enterText(find.byType(TextFormField).last, '350');
      await tester.enterText(find.byType(TextFormField).first, '4');
      expect(fieldText(tester, 1), '350');
    });

    testWidgets('a food without any weight asks for one', (tester) async {
      await openKeepDialog(
        tester,
        _meal(total: null, serving: null, source: MealSourceEntity.custom),
      );
      expect(fieldText(tester, 1), '');
      await tester.tap(find.text(l10nEn.buttonSaveLabel));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(repository.added, isEmpty);
    });

    testWidgets('a failed save is said', (tester) async {
      repository.failWrites = true;
      await openKeepDialog(tester, _meal());
      await tester.tap(find.text(l10nEn.buttonSaveLabel));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.preparedFoodSaveErrorLabel), findsOneWidget);
    });
  });
}
