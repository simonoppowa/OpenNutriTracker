import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/merge_custom_meals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/other_profile_diaries_usecase.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/custom_meals_tab.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Search and multi-select on the Custom Meals tab (#1138).
void main() {
  late _Library library;

  setUp(() {
    library = _Library([
      _meal('1', 'Nudeln mit Tomate'),
      _meal('2', 'Obstsalat'),
      _meal('3', 'Tomatensuppe', brands: 'Omas Küche'),
    ]);
  });

  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1,
    bool tabs = false,
  }) async {
    // Built here, so its handlers run on the tester's clock.
    final unused = _Unused();
    final bloc = CustomMealsBloc(
      library,
      unused,
      unused,
      unused,
      unused,
      unused,
      unused,
    )..add(LoadCustomMealsEvent());
    addTearDown(bloc.close);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        routes: {
          NavigationOptions.editMealRoute: (_) => const Text('edit screen'),
        },
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: DefaultTabController(
            length: tabs ? 2 : 1,
            child: Scaffold(
              appBar: AppBar(
                bottom: TabBar(
                  tabs: [
                    const Tab(text: 'Meals'),
                    if (tabs) const Tab(text: 'Other'),
                  ],
                ),
              ),
              body: BlocProvider.value(
                value: bloc,
                child: TabBarView(
                  children: [
                    const CustomMealsTab(usesImperialUnits: false),
                    if (tabs) const SizedBox(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder byId(String id) => find.bySemanticsIdentifier(id);

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(byId('custom-foods-selection-delete'));
    await tester.pumpAndSettle();
    await tester.tap(byId('custom-foods-bulk-delete-confirm'));
    await tester.pumpAndSettle();
  }

  testWidgets('the search finds words in any order, in name and brand', (
    tester,
  ) async {
    await pump(tester);
    expect(byId('custom-foods-list'), findsOneWidget);

    await tester.enterText(find.byType(TextField), ' tomate  nudeln ');
    await tester.pumpAndSettle();
    expect(find.text('Nudeln mit Tomate'), findsOneWidget);
    expect(find.text('Tomatensuppe'), findsNothing);

    await tester.enterText(find.byType(TextField), 'KÜCHE');
    await tester.pumpAndSettle();
    expect(find.text('Tomatensuppe'), findsOneWidget);
    expect(find.text('Obstsalat'), findsNothing);

    await tester.enterText(find.byType(TextField), 'pizza');
    await tester.pumpAndSettle();
    expect(find.text('No results found'), findsOneWidget);

    await tester.tap(byId('custom-foods-search-clear'));
    await tester.pumpAndSettle();
    expect(find.text('Obstsalat'), findsOneWidget);
  });

  testWidgets('a tap opens the meal to edit it, and selects once a long '
      'press started a selection', (tester) async {
    await pump(tester);

    await tester.longPress(find.text('Obstsalat'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    // The row's own delete and merge make way for the marks.
    expect(byId('custom-foods-merge-open'), findsNothing);
    expect(find.byIcon(Icons.radio_button_unchecked_rounded), findsNWidgets(2));

    await tester.tap(find.text('Tomatensuppe'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);

    // Taking the last one off again ends the selection.
    await tester.tap(find.text('Tomatensuppe'));
    await tester.tap(find.text('Obstsalat'));
    await tester.pumpAndSettle();
    expect(byId('custom-foods-selection-delete'), findsNothing);
    await tester.tap(find.text('Obstsalat'));
    await tester.pumpAndSettle();
    expect(find.text('edit screen'), findsOneWidget);
  });

  testWidgets('the confirmation counts every selected meal, those a search '
      'hides too, and deletes them', (tester) async {
    await pump(tester);
    await tester.longPress(find.text('Obstsalat'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'nudeln');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nudeln mit Tomate'));
    await tester.pumpAndSettle();
    // Nothing found: the count and the way out stay on screen.
    await tester.enterText(find.byType(TextField), 'pizza');
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(byId('custom-foods-selection-delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 2 custom meals?'), findsOneWidget);
    expect(find.textContaining('will be kept'), findsOneWidget);
    await tester.tap(byId('custom-foods-bulk-delete-confirm'));
    await tester.pumpAndSettle();

    expect(library.names, ['Tomatensuppe']);
    expect(find.byType(SnackBar), findsNothing);
    expect(byId('custom-foods-selection-delete'), findsNothing);
  });

  testWidgets('"Select all" takes every meal the search shows', (tester) async {
    await pump(tester);
    await tester.longPress(find.text('Obstsalat'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'tomate');
    await tester.pumpAndSettle();
    await tester.tap(byId('custom-foods-selection-all'));
    await tester.pumpAndSettle();
    expect(find.text('3 selected'), findsOneWidget);

    await tester.tap(byId('custom-foods-selection-cancel'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Tomatensuppe'));
    await tester.pumpAndSettle();
    await tester.tap(byId('custom-foods-selection-all'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);

    await confirm(tester);
    expect(library.names, ['Obstsalat']);
  });

  testWidgets('two old meals known by the same name count as two, for both '
      'are deleted', (tester) async {
    library.meals
      ..add(_meal(null, 'Suppe'))
      ..add(_meal(null, 'Suppe'));
    await pump(tester);
    await tester.longPress(find.text('Suppe').first);
    await tester.pumpAndSettle();

    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(byId('custom-foods-selection-delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 2 custom meals?'), findsOneWidget);
  });

  testWidgets('leaving the tab closes the keyboard of its search', (
    tester,
  ) async {
    await pump(tester, tabs: true);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();

    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('cancelling, in the dialog or the bar, deletes nothing', (
    tester,
  ) async {
    await pump(tester);
    await tester.longPress(find.text('Obstsalat'));
    await tester.pumpAndSettle();

    await tester.tap(byId('custom-foods-selection-delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 1 custom meal?'), findsOneWidget);
    await tester.tap(byId('custom-foods-bulk-delete-cancel'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    await tester.tap(byId('custom-foods-selection-cancel'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsNothing);
    expect(library.names, hasLength(3));
  });

  testWidgets('a delete that fails in part says so and keeps the rest '
      'selected', (tester) async {
    library.failing = '2';
    await pump(tester);
    await tester.longPress(find.text('Obstsalat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomatensuppe'));
    await tester.pumpAndSettle();

    await confirm(tester);

    expect(library.names, ['Nudeln mit Tomate', 'Obstsalat']);
    expect(find.textContaining('Deleted 1 of 2 custom meals'), findsOneWidget);
    expect(find.text('1 selected'), findsOneWidget);
  });

  testWidgets('deleting them all leaves the empty message', (tester) async {
    await pump(tester);
    await tester.longPress(find.text('Obstsalat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomatensuppe'));
    await tester.tap(find.text('Nudeln mit Tomate'));
    await tester.pumpAndSettle();

    await confirm(tester);

    expect(find.text('No custom meals saved yet.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a long name and large text do not overflow while selecting', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    library.meals.add(_meal('4', 'Kartoffel-Lauch-Auflauf ' * 6));
    await pump(tester, textScale: 2);

    await tester.longPress(find.text('Obstsalat'));
    await tester.pumpAndSettle();

    expect(find.text('1 selected'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _Library implements CustomMealDataSource {
  _Library(this.meals);

  final List<MealDBO> meals;
  String? failing;

  List<String?> get names => meals.map((m) => m.name).toList();

  @override
  List<MealDBO> getAllCustomMeals() => List.of(meals);

  @override
  Future<void> deleteCustomMeal(String mealKey) async {
    if (mealKey == failing) throw const FormatException('disk full');
    meals.removeWhere((m) => (m.code ?? m.name) == mealKey);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

/// Everything else the bloc is given. A bulk delete must not reach the diary.
class _Unused
    implements
        GetIntakeUsecase,
        DeleteIntakeUsecase,
        AddTrackedDayUsecase,
        MergeCustomMealsUseCase,
        FavouriteMealRepository,
        OtherProfileDiariesUsecase {
  @override
  Future<void> keepLatestCustomMealSnapshot(String libraryKey) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

MealDBO _meal(String? code, String name, {String? brands}) =>
    MealDBO.fromMealEntity(
      MealEntity(
        code: code,
        name: name,
        brands: brands,
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: 'g',
        servingSize: null,
        nutriments: MealNutrimentsEntity.empty(),
        source: MealSourceEntity.custom,
      ),
    );
