import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/split_recipe_intake_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/test_l10n.dart';

/// #1264: the card menu's "Split into ingredients".

class _FakeSplit extends Fake implements SplitRecipeIntakeUsecase {
  bool available = true;
  bool keepsNutrition = true;
  double splitAmount = 60;
  bool result = true;
  Object? error;
  Completer<void>? gate;
  final done = <String>[];

  @override
  bool canSplit(IntakeEntity intake) =>
      available && intake.meal.source == MealSourceEntity.recipe;

  @override
  RecipeSplit? preview(IntakeEntity intake) => !available
      ? null
      : RecipeSplit(
          original: intake,
          entries: [
            _intake('part', MealSourceEntity.custom, amount: splitAmount),
          ],
          keepsNutrition: keepsNutrition,
        );

  @override
  Future<bool> split(RecipeSplit split) async {
    done.add(split.original.id);
    await gate?.future;
    if (error != null) throw error!;
    return result;
  }
}

final _refreshed = <String>[];

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) => _refreshed.add('home');
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) => _refreshed.add('diary');
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) => _refreshed.add('day');
}

IntakeEntity _intake(
  String id,
  MealSourceEntity source, {
  double amount = 100,
}) => IntakeEntity(
  id: id,
  unit: 'g',
  amount: amount,
  type: IntakeTypeEntity.lunch,
  dateTime: DateTime(2026, 5, 4, 12, 30),
  meal: MealEntity(
    code: 'code-$id',
    name: 'Name of $id',
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: null,
    servingSize: null,
    nutriments: const MealNutrimentsEntity(
      energyKcal100: 200,
      carbohydrates100: 20,
      fat100: 10,
      proteins100: 5,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: source,
  ),
);

void main() {
  final locator = GetIt.instance;
  late _FakeSplit split;

  setUp(() {
    split = _FakeSplit();
    _refreshed.clear();
    locator.registerSingleton<SplitRecipeIntakeUsecase>(split);
    locator.registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new);
    locator.registerFactory<HomeBloc>(_FakeHomeBloc.new);
    locator.registerFactory<DiaryBloc>(_FakeDiaryBloc.new);
    locator.registerFactory<CalendarDayBloc>(_FakeCalendarDayBloc.new);
  });

  tearDown(locator.reset);

  Widget app({bool showList = true, double textScale = 1}) =>
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: !showList
                ? const SizedBox()
                : SingleChildScrollView(
                    child: IntakeVerticalList(
                      day: DateTime(2026, 5, 4),
                      title: 'Lunch',
                      listIcon: Icons.lunch_dining_outlined,
                      addMealType: AddMealType.lunchType,
                      intakeList: [
                        _intake('recipe', MealSourceEntity.recipe),
                        _intake('food', MealSourceEntity.custom),
                      ],
                      usesImperialUnits: false,
                      onDeleteIntakeCallback: (_, _) {},
                    ),
                  ),
          ),
        ),
      );

  Future<void> openMenu(WidgetTester tester, String id) async {
    await tester.tap(
      find.descendant(
        of: find.byKey(ValueKey(id)),
        matching: find.byIcon(Icons.more_vert_rounded),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openDialog(WidgetTester tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await openMenu(tester, 'recipe');
    await tester.tap(find.text(l10nEn.splitRecipeLabel));
    await tester.pumpAndSettle();
  }

  testWidgets('is offered on a recipe only', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await openMenu(tester, 'food');
    expect(find.text(l10nEn.shareFoodLabel), findsOneWidget);
    expect(find.text(l10nEn.splitRecipeLabel), findsNothing);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    await openMenu(tester, 'recipe');
    expect(find.text(l10nEn.splitRecipeLabel), findsOneWidget);
    expect(find.bySemanticsIdentifier('intake-split-recipe'), findsOneWidget);
  });

  testWidgets('is not offered when the ingredients are not known', (
    tester,
  ) async {
    split.available = false;
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await openMenu(tester, 'recipe');

    expect(find.text(l10nEn.shareFoodLabel), findsOneWidget);
    expect(find.text(l10nEn.splitRecipeLabel), findsNothing);
  });

  testWidgets('asks first, and Cancel changes nothing', (tester) async {
    await openDialog(tester);

    expect(find.text(l10nEn.splitRecipeDialogTitle), findsOneWidget);
    expect(find.text(l10nEn.splitRecipeDialogContent), findsOneWidget);
    // Nothing to warn about while the recipe still matches.
    expect(
      find.text(l10nEn.splitRecipeChangedLabel('200 kcal', '120 kcal')),
      findsNothing,
    );
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();

    expect(split.done, isEmpty);
    expect(_refreshed, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('says what changes when the recipe was edited', (tester) async {
    split.keepsNutrition = false;
    await openDialog(tester);

    expect(
      find.text(l10nEn.splitRecipeChangedLabel('200 kcal', '120 kcal')),
      findsOneWidget,
    );
  });

  testWidgets('says so when the energy stays and other values change', (
    tester,
  ) async {
    split
      ..keepsNutrition = false
      ..splitAmount = 100;
    await openDialog(tester);

    expect(find.text(l10nEn.splitRecipeNutrientsChangedLabel), findsOneWidget);
    expect(find.textContaining('200 kcal before'), findsNothing);
  });

  testWidgets('splits on OK and reloads Home and the Diary', (tester) async {
    await openDialog(tester);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(split.done, ['recipe']);
    expect(_refreshed.toSet(), {'home', 'diary', 'day'});
    expect(find.text(l10nEn.itemUpdatedSnackbar), findsOneWidget);
  });

  testWidgets('reports a failure and that nothing was changed', (tester) async {
    split.error = const FileSystemException('disk full');
    await openDialog(tester);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.splitRecipeErrorLabel), findsOneWidget);
    expect(find.text(l10nEn.itemUpdatedSnackbar), findsNothing);
  });

  testWidgets('reports a failure that could not be undone', (tester) async {
    split.error = const RecipeSplitNotUndoneException();
    await openDialog(tester);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.splitRecipeNotUndoneLabel), findsOneWidget);
    expect(find.text(l10nEn.splitRecipeErrorLabel), findsNothing);
  });

  testWidgets('reports an entry that has changed meanwhile', (tester) async {
    split.result = false;
    await openDialog(tester);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.splitRecipeErrorLabel), findsOneWidget);
    // The list shown is out of date.
    expect(_refreshed.toSet(), {'home', 'diary', 'day'});
  });

  testWidgets('reports a recipe deleted while the menu was open', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await openMenu(tester, 'recipe');
    split.available = false;
    await tester.tap(find.text(l10nEn.splitRecipeLabel));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(l10nEn.splitRecipeErrorLabel), findsOneWidget);
  });

  testWidgets('finishes when the list is gone before the write ends', (
    tester,
  ) async {
    split.gate = Completer<void>();
    await openDialog(tester);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(showList: false));
    split.gate!.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(_refreshed.toSet(), {'home', 'diary', 'day'});
    expect(find.text(l10nEn.itemUpdatedSnackbar), findsOneWidget);
  });

  testWidgets('the dialog fits a small phone at a large text size', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    split.keepsNutrition = false;
    await openDialog(tester);
    await tester.pumpWidget(app(textScale: 2));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(l10nEn.dialogOKLabel).hitTestable(), findsOneWidget);
  });
}
