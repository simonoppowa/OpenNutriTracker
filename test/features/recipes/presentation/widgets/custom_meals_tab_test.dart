import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/custom_meals_tab.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Holds the state it is given, and records the events it is sent.
class _FakeCustomMealsBloc extends Cubit<CustomMealsState>
    implements CustomMealsBloc {
  _FakeCustomMealsBloc(super.initialState);

  final events = <CustomMealsEvent>[];

  @override
  void add(CustomMealsEvent event) => events.add(event);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

void main() {
  Future<_FakeCustomMealsBloc> pumpTab(
    WidgetTester tester,
    List<MealEntity> meals,
  ) async {
    final bloc = _FakeCustomMealsBloc(CustomMealsLoadedState(meals: meals));
    addTearDown(bloc.close);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: BlocProvider<CustomMealsBloc>.value(
            value: bloc,
            child: const CustomMealsTab(usesImperialUnits: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return bloc;
  }

  // The meal library is shared, so a delete reaches the diaries of profiles
  // the user is not looking at (#1421). They have to know before confirming.
  testWidgets('the delete dialog says entries go in every profile', (
    tester,
  ) async {
    await pumpTab(tester, [MealEntity.empty()]);

    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('every profile'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('in this profile'), findsNothing);
  });

  testWidgets('the merge dialog says entries change in every profile', (
    tester,
  ) async {
    MealEntity named(String name) => MealEntity(
      code: name,
      name: name,
      url: null,
      mealQuantity: null,
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: 'g',
      servingSize: null,
      nutriments: MealNutrimentsEntity.empty(),
      source: MealSourceEntity.custom,
    );
    await pumpTab(tester, [named('Oats'), named('Rice')]);

    // Merge from the first row, into it.
    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merge with another custom meal'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Rice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Merge custom meals?'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('logged with Rice in every profile'),
      ),
      findsOneWidget,
    );
  });

  // A failure used to leave the tab blank. The meal is still in the library,
  // so the list has to stay for the user to try again from.
  testWidgets('a failed delete or merge says so and keeps the list', (
    tester,
  ) async {
    final bloc = await pumpTab(tester, [MealEntity.empty()]);

    bloc.emit(CustomMealsLoadingState());
    await tester.pump();
    bloc.emit(CustomMealsChangeFailedState(meals: [MealEntity.empty()]));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining("Couldn't finish this change"),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
  });

  testWidgets('a list that cannot be loaded says so and can be tried again', (
    tester,
  ) async {
    final bloc = await pumpTab(tester, []);

    bloc.emit(CustomMealsFailedState());
    await tester.pumpAndSettle();
    expect(find.text('Error while loading custom meals'), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('custom-foods-retry'));
    expect(bloc.events.single, isA<LoadCustomMealsEvent>());
  });

  // Edge-to-edge draws the navigation bar over the list; its end clears
  // the bar so the last meal can be scrolled into reach.
  testWidgets('the list ends above the navigation bar', (tester) async {
    // As a device reports a 48 dp bar, at 3x.
    tester.view.padding = const FakeViewPadding(bottom: 144);
    tester.view.viewPadding = const FakeViewPadding(bottom: 144);
    addTearDown(tester.view.reset);
    final navigationBar = 144 / tester.view.devicePixelRatio;

    await pumpTab(tester, [MealEntity.empty()]);

    final padding = tester.widget<ListView>(find.byType(ListView)).padding!;
    expect(
      padding.resolve(TextDirection.ltr).bottom,
      greaterThanOrEqualTo(navigationBar),
    );
  });

  testWidgets('the search does not need the accents', (tester) async {
    MealEntity named(String name) => MealEntity(
      code: name,
      name: name,
      url: null,
      mealQuantity: null,
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: 'g',
      servingSize: '',
      nutriments: MealNutrimentsEntity.empty(),
      source: MealSourceEntity.custom,
    );
    await pumpTab(tester, [named('Crème brûlée'), named('Riz au lait')]);

    await tester.enterText(find.byType(TextField), 'creme');
    await tester.pump();
    expect(find.text('Crème brûlée'), findsOneWidget);
    expect(find.text('Riz au lait'), findsNothing);

    await tester.enterText(find.byType(TextField), '  ');
    await tester.pump();
    expect(find.text('Riz au lait'), findsOneWidget);
  });
}
